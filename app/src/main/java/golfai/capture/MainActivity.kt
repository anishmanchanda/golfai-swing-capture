package golfai.capture

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ImageFormat
import android.graphics.Paint
import android.hardware.camera2.CameraCharacteristics
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.hardware.camera2.CameraManager
import android.media.ImageReader
import android.media.MediaMetadataRetriever
import android.os.BatteryManager
import android.os.Bundle
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.view.MotionEvent
import android.view.TextureView
import android.view.View
import android.view.WindowManager
import android.widget.Button
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import golfai.Outbox
import golfai.Roi
import golfai.captureRotation
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.atan2
import kotlin.math.max
import kotlin.math.min

/**
 * MVP screen. Two ways to start:
 *  - The Start button films with the camera. Drag on the preview to set the hitting area first.
 *  - adb starts the brief's file test:
 *    adb shell am start -n golfai.capture/.MainActivity --es video <path> --es server <url> --es roi x,y,w,h
 *
 * Upright phones and videos (DESIGN.md D19): the screen stays locked to landscape, but files get their analysis
 * size and rotation from the video's metadata, and the camera gets the phone's orientation from gravity at Start.
 */
class MainActivity : Activity() {
    private lateinit var preview: TextureView
    private lateinit var area: AreaOverlay
    private lateinit var status: TextView
    private lateinit var startStop: Button
    private lateinit var serverField: EditText
    private val ui = Handler(Looper.getMainLooper())
    // 640x360 lost a small, distant golfer on the brief's first video. Check the cost on a real phone.
    private val analysisWidth = 960
    private val analysisHeight = 540

    private var session: CaptureSession? = null
    private var analyzer: PoseAnalyzer? = null
    private var camera: CameraSource? = null
    private var file: FileSource? = null
    private var reader: ImageReader? = null
    private var worker: HandlerThread? = null
    private var outbox: Outbox? = null
    private var uploader: Thread? = null
    private var telemetry: File? = null
    private var startedAt = 0L
    private var lastLogAt = -1L
    private var startBattery = 0
    private var lastMessage = ""
    private val gravity = FloatArray(3) // latest accelerometer reading, in the phone's natural (portrait) axes
    @Volatile private var gravitySeen = false
    // The last orientation gravity could tell. A stand that leans far back reads as "flat" at the moment Start is
    // pressed; the screen is locked to landscape, so falling back to it filmed an upright phone as landscape (15 Nov).
    @Volatile private var lastOrientation: Int? = null
    private val gravityListener = object : SensorEventListener {
        override fun onSensorChanged(event: SensorEvent) {
            event.values.copyInto(gravity, endIndex = 3)
            gravitySeen = true
            tiltOrientation()?.let { lastOrientation = it }
        }
        override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
    }

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        window.attributes = window.attributes.apply { screenBrightness = 0.1f } // sessions run with a dim screen

        preview = TextureView(this)
        area = AreaOverlay(this)
        status = TextView(this).apply { textSize = 12f }
        startStop = Button(this).apply {
            text = "Start"
            setOnClickListener { if (session == null) startCameraIfAllowed() else finishSession("Stopped.") }
        }
        val testClip = Button(this).apply {
            text = "Test clip (last 3 s)"
            setOnClickListener { session?.saveTestClip() }
        }
        serverField = EditText(this).apply {
            hint = "Upload server URL (optional)"
            textSize = 12f
            setSingleLine()
            setText(getPreferences(MODE_PRIVATE).getString("server", ""))
        }
        val side = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            addView(startStop)
            addView(testClip)
            addView(serverField)
            addView(status)
        }
        val stage = FrameLayout(this).apply {
            addView(preview)
            addView(area)
        }
        setContentView(LinearLayout(this).apply {
            fitsSystemWindows = true // Android 15 draws edge to edge; without this, the status bar covers the buttons
            addView(stage, LinearLayout.LayoutParams(0, -1, 2f))
            addView(ScrollView(context).apply { addView(side) }, LinearLayout.LayoutParams(0, -1, 1f))
        })

        val video = intent.getStringExtra("video")
        if (video != null) {
            intent.getStringExtra("server")?.let { serverField.setText(it) }
            startFile(video, Roi.parse(intent.getStringExtra("roi")))
        }
    }

    override fun onResume() {
        super.onResume()
        // The screen is locked to landscape, so display rotation can't see an upright phone; gravity can.
        val sensors = getSystemService(SensorManager::class.java)
        sensors.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)?.let {
            sensors.registerListener(gravityListener, it, SensorManager.SENSOR_DELAY_UI)
        }
    }

    override fun onPause() {
        super.onPause()
        getSystemService(SensorManager::class.java).unregisterListener(gravityListener)
    }

    override fun onStop() {
        super.onStop()
        // The camera stops in the background, so the session ends rather than silently recording nothing.
        if (camera != null) finishSession("Stopped: the app left the screen.")
    }

    override fun onDestroy() {
        super.onDestroy()
        uploader?.interrupt()
    }

    override fun onRequestPermissionsResult(code: Int, names: Array<String>, results: IntArray) {
        if (results.firstOrNull() == PackageManager.PERMISSION_GRANTED) startCameraIfAllowed()
        else show("Camera permission is needed to film.")
    }

    private fun startCameraIfAllowed() {
        if (checkSelfPermission(Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(arrayOf(Manifest.permission.CAMERA), 1)
            return
        }
        val current = begin("camera", area.roi(), cameraRotation(), analysisWidth to analysisHeight)
        camera = CameraSource(
            this, current.first, current.second, preview.surfaceTexture, intent.getStringExtra("streams") ?: "all",
            // The GPU relay by default: the direct camera-to-encoder path saved noise on the vivo (rounds 1-4).
            // --es encoder default gives the old direct path.
            intent.getStringExtra("encoder") ?: "gl",
        ) { message -> ui.post { finishSession(message) } }.also { it.start() }
    }

    private fun startFile(path: String, roi: Roi) {
        val (size, rotation) = videoShape(path)
        val current = begin(File(path).name, roi, rotation, size)
        file = FileSource(path, current.first, current.second.surface) { error ->
            ui.post { finishSession(error?.let { "File test failed: $it" } ?: "File test finished.") }
        }.also { it.start() }
    }

    /**
     * Analysis size and rotation for a video file. The decoder hands over frames as stored, so the size keeps the
     * stored frame's shape with the long side 960 (1080x1920 gives 540x960), and the rotation tag says how far to
     * turn them clockwise to stand upright.
     */
    private fun videoShape(path: String): Pair<Pair<Int, Int>, Int> {
        val meta = MediaMetadataRetriever()
        try {
            meta.setDataSource(path)
            val w = meta.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)?.toIntOrNull()
            val h = meta.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)?.toIntOrNull()
            val rotation = meta.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull()
                ?.let { ((it % 360) + 360) % 360 }?.takeIf { it % 90 == 0 } ?: 0
            val size = if (w == null || h == null || w <= 0 || h <= 0) analysisWidth to analysisHeight else {
                val short = (960.0 * min(w, h) / max(w, h)).toInt() and 1.inv() // even, for YUV 4:2:0
                if (w >= h) 960 to short else short to 960
            }
            android.util.Log.i("SwingCapture", "video ${w}x$h rotation=$rotation analysis=${size.first}x${size.second}")
            return size to rotation
        } catch (e: RuntimeException) {
            android.util.Log.w("SwingCapture", "no video metadata, using ${analysisWidth}x$analysisHeight rotation 0: $e")
            return (analysisWidth to analysisHeight) to 0
        } finally {
            meta.release()
        }
    }

    private fun begin(videoName: String, roi: Roi, rotation: Int, defaultSize: Pair<Int, Int>): Triple<CaptureSession, ImageReader, Handler> {
        val root = getExternalFilesDir(null)!!
        val id = intent.getStringExtra("session")
            ?: "s" + SimpleDateFormat("yyyyMMdd-HHmmss", Locale.ROOT).format(Date())
        val dir = File(root, "sessions/$id").apply { mkdirs() }
        File(dir, "DONE").delete()

        val server = serverField.text.toString().trim().ifEmpty { null }
        getPreferences(MODE_PRIVATE).edit().putString("server", server).apply()
        val box = Outbox(File(root, "outbox"), server)
        startUploader(box)
        outbox = box

        startBattery = batteryPercent()
        val current = CaptureSession(id, dir, box, videoName, { (startBattery - batteryPercent()).toDouble() }, rotation,
            net = SwingNetRunner.create(this).also { android.util.Log.i("SwingCapture", if (it == null) "SwingNet: not in this build" else "SwingNet: on") })
        val thread = HandlerThread("analysis").also { it.start(); worker = it }
        val handler = Handler(thread.looper)
        val size = intent.getStringExtra("analysis")?.split("x")?.mapNotNull { it.toIntOrNull() }
        val images = ImageReader.newInstance(
            size?.getOrNull(0) ?: defaultSize.first, size?.getOrNull(1) ?: defaultSize.second, ImageFormat.YUV_420_888, 4,
        )
        // The file test also saves its pose, so it can be compared with the laptop's on the same video.
        val poseLog = if (intent.getStringExtra("video") != null) {
            File(dir, "landmarks.csv").bufferedWriter().apply {
                write("# video=$videoName\nt_ms,lwx,lwy,rwx,rwy,lsx,lsy,rsx,rsy,lhx,lhy,rhx,rhy\n")
            }
        } else null
        val pose = PoseAnalyzer(this, current, roi, rotation, poseLog).also { it.attach(images, handler) }

        session = current
        analyzer = pose
        reader = images
        startedAt = SystemClock.elapsedRealtime()
        lastLogAt = -1
        telemetry = File(dir, "telemetry.csv").apply {
            writeText("elapsed_s,battery_pct,battery_temp_c,thermal_status,frames_seen,frames_analysed,pose_runs,frames_dropped,clips,lost_clips,pending_uploads,buffer_mb\n")
        }
        startStop.text = "Stop"
        area.visibility = View.GONE
        ui.post(tick)
        return Triple(current, images, handler)
    }

    /** The display's rotation constant; `display` needs Android 11 and minSdk is 29, so read it from the window manager. */
    @Suppress("DEPRECATION")
    private fun displayRotation() = windowManager.defaultDisplay.rotation

    private fun cameraRotation(): Int {
        val manager = getSystemService(CameraManager::class.java)
        val back = manager.cameraIdList.firstOrNull {
            manager.getCameraCharacteristics(it).get(CameraCharacteristics.LENS_FACING) == CameraCharacteristics.LENS_FACING_BACK
        } ?: return 0
        val sensor = manager.getCameraCharacteristics(back).get(CameraCharacteristics.SENSOR_ORIENTATION) ?: 0
        val displayDegrees = displayRotation() * 90
        val device = deviceOrientation()
        // captureRotation takes the display's rotation; a phone turned d degrees clockwise is a display at 360 - d.
        val rotation = captureRotation(sensor, if (device == null) displayDegrees else (360 - device) % 360)
        android.util.Log.i("SwingCapture", "sensor=$sensor display=$displayDegrees device=${device ?: "unknown"} tilt_now=${tiltOrientation() ?: "flat"} rotation=$rotation")
        show(if (rotation == 90 || rotation == 270) "Filming upright (portrait)." else "Filming sideways (landscape).")
        return rotation
    }

    /**
     * How far the phone is turned clockwise from upright portrait, to the nearest 90 degrees, from gravity.
     * Same formula as Android's OrientationEventListener. Null if there's no reading yet or the phone lies flat.
     */
    private fun deviceOrientation(): Int? = tiltOrientation() ?: lastOrientation

    private fun tiltOrientation(): Int? {
        if (!gravitySeen) return null
        val x = -gravity[0]
        val y = -gravity[1]
        val z = -gravity[2]
        if ((x * x + y * y) * 4 < z * z) return null // too flat to tell
        val degrees = 90 - Math.round(Math.toDegrees(atan2(-y, x).toDouble())).toInt()
        val clockwise = ((degrees % 360) + 360) % 360
        return ((clockwise + 45) / 90 % 4) * 90
    }

    private fun finishSession(message: String) {
        val current = session ?: return
        session = null
        ui.removeCallbacks(tick)
        logRow(current)
        camera?.stop()
        file?.stop()
        val pose = analyzer
        val images = reader
        val thread = worker
        val handler = thread?.let { Handler(it.looper) }
        camera = null
        file = null
        analyzer = null
        reader = null
        worker = null
        startStop.text = "Start"
        area.visibility = View.VISIBLE
        show("$message Saving...")
        Thread {
            handler?.let { pose?.finish(it) }
            thread?.quitSafely()
            thread?.join(5_000)
            images?.close()
            current.close()
            File(getExternalFilesDir(null), "sessions/${current.id}/DONE").writeText(message)
            ui.post { show("$message ${current.clipCount} clips, ${current.lostClips} lost.") }
        }.start()
    }

    /** Keeps trying in the background, so uploads resume whenever the network comes back. */
    private fun startUploader(box: Outbox) {
        uploader?.interrupt()
        uploader = Thread {
            try {
                while (!Thread.currentThread().isInterrupted) {
                    box.drainOnce()
                    Thread.sleep(5_000)
                }
            } catch (_: InterruptedException) {
                // the session or app is going away; anything unsent stays on disk
            }
        }.apply {
            isDaemon = true
            start()
        }
    }

    private val tick = object : Runnable {
        override fun run() {
            val current = session ?: return
            val elapsed = SystemClock.elapsedRealtime() - startedAt
            if (lastLogAt < 0 || elapsed - lastLogAt >= 30_000) {
                lastLogAt = elapsed
                logRow(current)
                current.refreshResult()
            }
            val seconds = max(1.0, elapsed / 1000.0)
            status.text = String.format(
                Locale.ROOT,
                "run: %d s\nvideo: %.1f fps\npose: %.1f fps\nswings saved: %d\nlost: %d\nbuffer: %.1f MB\nbattery used: %d%%\nbattery temp: %.1f C\nthermal: %s\nuploads waiting: %d\n\n%s",
                elapsed / 1000, current.samplesSeen / seconds, current.poseRuns / seconds, current.clipCount,
                current.lostClips, current.bufferBytes / 1e6, startBattery - batteryPercent(), batteryTempC(),
                thermalStatus(), outbox?.pendingCount ?: 0, lastMessage,
            )
            ui.postDelayed(this, 1000)
        }
    }

    private fun logRow(current: CaptureSession) {
        val analysed = analyzer?.framesAnalysed ?: 0
        android.util.Log.i("SwingCapture", "frames=${current.samplesSeen} analysed=$analysed pose=${current.poseRuns} ${analyzer?.timings}")
        telemetry?.appendText(
            String.format(
                Locale.ROOT, "%d,%d,%.1f,%s,%d,%d,%d,%d,%d,%d,%d,%.1f\n",
                (SystemClock.elapsedRealtime() - startedAt) / 1000, batteryPercent(), batteryTempC(), thermalStatus(),
                current.samplesSeen, analysed, current.poseRuns, max(0, current.samplesSeen - analysed),
                current.clipCount, current.lostClips, outbox?.pendingCount ?: 0, current.bufferBytes / 1e6,
            ),
        )
    }

    private fun show(message: String) {
        lastMessage = message
        status.text = message
    }

    private fun batteryPercent() =
        getSystemService(BatteryManager::class.java).getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)

    private fun batteryTempC(): Double {
        val sticky = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        return (sticky?.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, 0) ?: 0) / 10.0
    }

    private fun thermalStatus() = when (getSystemService(PowerManager::class.java).currentThermalStatus) {
        PowerManager.THERMAL_STATUS_NONE -> "none"
        PowerManager.THERMAL_STATUS_LIGHT -> "light"
        PowerManager.THERMAL_STATUS_MODERATE -> "moderate"
        PowerManager.THERMAL_STATUS_SEVERE -> "severe"
        PowerManager.THERMAL_STATUS_CRITICAL -> "critical"
        PowerManager.THERMAL_STATUS_EMERGENCY -> "emergency"
        PowerManager.THERMAL_STATUS_SHUTDOWN -> "shutdown"
        else -> "unknown"
    }
}

/** Drag on the preview to mark the hitting area. Nothing drawn means the whole frame. */
private class AreaOverlay(context: Context) : View(context) {
    private val paint = Paint().apply {
        color = Color.YELLOW
        style = Paint.Style.STROKE
        strokeWidth = 4f
    }
    private var x0 = 0f
    private var y0 = 0f
    private var x1 = 0f
    private var y1 = 0f

    fun roi(): Roi {
        val w = kotlin.math.abs(x1 - x0) / max(1, width)
        val h = kotlin.math.abs(y1 - y0) / max(1, height)
        if (w < 0.1f || h < 0.1f) return Roi()
        return Roi(min(x0, x1).toDouble() / width, min(y0, y1).toDouble() / height, w.toDouble(), h.toDouble())
    }

    @SuppressLint("ClickableViewAccessibility")
    override fun onTouchEvent(event: MotionEvent): Boolean {
        if (event.action == MotionEvent.ACTION_DOWN) {
            x0 = event.x
            y0 = event.y
        }
        x1 = event.x.coerceIn(0f, width.toFloat())
        y1 = event.y.coerceIn(0f, height.toFloat())
        invalidate()
        return true
    }

    override fun onDraw(canvas: Canvas) {
        canvas.drawRect(min(x0, x1), min(y0, y1), max(x0, x1), max(y0, y1), paint)
    }
}
