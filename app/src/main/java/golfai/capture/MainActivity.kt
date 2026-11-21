package golfai.capture

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.ImageFormat
import android.graphics.Outline
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.SurfaceTexture
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.media.AudioManager
import android.media.ImageReader
import android.media.MediaMetadataRetriever
import android.media.MediaPlayer
import android.media.ToneGenerator
import android.os.BatteryManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.provider.MediaStore
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.Surface
import android.view.TextureView
import android.view.View
import android.view.ViewGroup
import android.view.ViewOutlineProvider
import android.view.WindowInsets
import android.view.WindowManager
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.Switch
import android.widget.TextView
import golfai.Outbox
import golfai.Roi
import golfai.SwingPhase
import golfai.SwingResult
import golfai.captureRotation
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.atan2
import kotlin.math.max
import kotlin.math.min

/**
 * The one screen (docs/UI_SPEC.md, "Phone app"). Two ways to start:
 *  - Start films with the camera. Drag on the preview to set the hitting area first.
 *  - adb starts the brief's file test:
 *    adb shell am start -n golfai.capture/.MainActivity --es video <path> --es server <url> --es roi x,y,w,h
 *    (--ez replay true also plays each saved clip in the corner; off by default so file runs keep their speed.)
 *
 * Upright phones and videos (DESIGN.md D19): the screen stays locked to landscape, but files get their analysis
 * size and rotation from the video's metadata, and the camera gets the phone's orientation from gravity at Start.
 * Long-press the status bar during a camera session to save a test clip (docs/CAMERA_CLIP_TEST.md).
 */
class MainActivity : Activity() {
    private lateinit var preview: TextureView
    private lateinit var area: AreaOverlay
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
    private var setup: SetupCamera? = null
    private var starting = false
    private var resumed = false
    private var startedAt = 0L
    private var lastLogAt = -1L
    private var startBattery = 0
    private var peakThermal = PowerManager.THERMAL_STATUS_NONE
    private var sessionRotation = 0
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

    private val prefs by lazy { getPreferences(MODE_PRIVATE) }
    private val fileTest get() = intent.getStringExtra("video") != null
    private val replayOn get() = !fileTest || intent.getBooleanExtra("replay", false)
    private var tone: ToneGenerator? = null
    private var player: MediaPlayer? = null
    private var replaySurface: Surface? = null
    private var pendingReplay: File? = null

    // Views, all built in code (no layout files).
    private lateinit var overlay: FrameLayout
    private lateinit var hint: TextView
    private lateinit var status: LinearLayout
    private lateinit var timeText: TextView
    private lateinit var swingsText: TextView
    private lateinit var batteryText: TextView
    private lateinit var heatDot: View
    private lateinit var message: TextView
    private lateinit var gear: FrameLayout
    private lateinit var reset: TextView
    private lateinit var startButton: TextView
    private lateinit var phases: List<TextView>
    private lateinit var phaseStrip: LinearLayout
    private lateinit var savedCard: LinearLayout
    private lateinit var savedTitle: TextView
    private lateinit var savedTempo: TextView
    private lateinit var replayCard: FrameLayout
    private lateinit var replayView: TextureView
    private lateinit var endScreen: FrameLayout
    private lateinit var endCard: LinearLayout
    private lateinit var endTitle: TextView
    private lateinit var endCaption: TextView
    private lateinit var endStats: List<Pair<TextView, TextView>>
    private lateinit var sheet: FrameLayout

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        buildUi()
        hideSystemBars() // after setContentView: on the vivo (Android 13) the window has no insets controller before it (crash, 21 Nov)

        val video = intent.getStringExtra("video")
        if (video != null) {
            intent.getStringExtra("server")?.let { prefs.edit().putString("server", it).apply() }
            startFile(video, Roi.parse(intent.getStringExtra("roi")))
        } else if (!cameraAllowed()) {
            requestPermissions(arrayOf(Manifest.permission.CAMERA), 1)
        }
    }

    override fun onResume() {
        super.onResume()
        resumed = true
        // The screen is locked to landscape, so display rotation can't see an upright phone; gravity can.
        val sensors = getSystemService(SensorManager::class.java)
        sensors.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)?.let {
            sensors.registerListener(gravityListener, it, SensorManager.SENSOR_DELAY_UI)
        }
        openSetup()
    }

    override fun onPause() {
        super.onPause()
        resumed = false
        getSystemService(SensorManager::class.java).unregisterListener(gravityListener)
        closeSetup()
    }

    override fun onStop() {
        super.onStop()
        // The camera stops in the background, so the session ends rather than silently recording nothing.
        if (camera != null) finishSession("Stopped: the app left the screen.")
    }

    override fun onDestroy() {
        super.onDestroy()
        uploader?.interrupt()
        stopReplay()
        tone?.release()
    }

    override fun onRequestPermissionsResult(code: Int, names: Array<String>, results: IntArray) {
        if (results.firstOrNull() == PackageManager.PERMISSION_GRANTED) openSetup()
        else show("Camera permission is needed to film", Look.warning)
    }

    // ---- Setup (before Start) ----

    private fun cameraAllowed() = checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED

    /** Preview and setup helper, only on the setup screen of a camera session. */
    private fun openSetup() {
        if (fileTest || session != null || setup != null || starting || endScreen.visibility == View.VISIBLE) return
        if (!cameraAllowed() || preview.surfaceTexture == null) return
        setup = SetupCamera(this, preview, ::previewTurn) { h ->
            when (h) {
                SetupCamera.Hint.LOOKING -> setHint("Looking for the golfer…", false)
                SetupCamera.Hint.FEET -> setHint("Step back, your feet aren't in frame", false)
                SetupCamera.Hint.READY -> setHint("Ready", true)
            }
        }.also { it.start() }
        setHint("Looking for the golfer…", false)
        hint.slideIn()
    }

    private fun closeSetup(then: () -> Unit = {}) {
        val current = setup ?: return then()
        setup = null
        current.stop(then)
    }

    private fun setHint(text: String, ready: Boolean) {
        hint.text = text
        hint.setTextColor(if (ready) Look.background else Look.text)
        hint.background = shape(if (ready) Look.green else Look.glass, stroke = if (ready) null else Look.hairline)
    }

    /** The display's rotation constant; `display` needs Android 11 and minSdk is 29, so read it from the window manager. */
    @Suppress("DEPRECATION")
    private fun displayRotation() = windowManager.defaultDisplay.rotation

    /** Degrees to turn the screen's preview clockwise so the golfer is upright, when the phone is held unlike the screen. */
    private fun previewTurn(): Int {
        val device = deviceOrientation() ?: return 0
        val assumed = (360 - displayRotation() * 90) % 360 // the phone turn the landscape display stands for
        return ((device - assumed) % 360 + 360) % 360
    }

    private fun onStartPressed() {
        if (session != null) return finishSession("Stopped.")
        if (starting) return
        if (!cameraAllowed()) return requestPermissions(arrayOf(Manifest.permission.CAMERA), 1)
        starting = true
        hint.fadeOut()
        // The setup camera must let go before the session camera opens, or a phone can say it's in use.
        closeSetup {
            starting = false
            if (resumed) startCameraIfAllowed() // not if the app left the screen meanwhile
            else openSetup()
        }
    }

    // ---- Session (pipeline unchanged) ----

    private fun startCameraIfAllowed() {
        if (!cameraAllowed()) {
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

        // The upload server comes from --es server, remembered for later camera sessions. Settings has no field for it.
        val server = prefs.getString("server", null)?.trim()?.ifEmpty { null }
        val box = Outbox(File(root, "outbox"), server)
        startUploader(box)
        outbox = box

        startBattery = batteryPercent()
        val current = CaptureSession(id, dir, box, videoName, { (startBattery - batteryPercent()).toDouble() }, rotation,
            net = SwingNetRunner.create(this).also { android.util.Log.i("SwingCapture", if (it == null) "SwingNet: not in this build" else "SwingNet: on") },
            onSaved = { swing, clip -> ui.post { swingSaved(swing, clip) } })
        val thread = HandlerThread("analysis").also { it.start(); worker = it }
        val handler = Handler(thread.looper)
        val size = intent.getStringExtra("analysis")?.split("x")?.mapNotNull { it.toIntOrNull() }
        val images = ImageReader.newInstance(
            size?.getOrNull(0) ?: defaultSize.first, size?.getOrNull(1) ?: defaultSize.second, ImageFormat.YUV_420_888, 4,
        )
        // The file test also saves its pose, so it can be compared with the laptop's on the same video.
        val poseLog = if (fileTest) {
            File(dir, "landmarks.csv").bufferedWriter().apply {
                write("# video=$videoName\nt_ms,lwx,lwy,rwx,rwy,lsx,lsy,rsx,rsy,lhx,lhy,rhx,rhy\n")
            }
        } else null
        val pose = PoseAnalyzer(this, current, roi, rotation, poseLog).also { it.attach(images, handler) }

        session = current
        analyzer = pose
        reader = images
        sessionRotation = rotation
        startedAt = SystemClock.elapsedRealtime()
        lastLogAt = -1
        peakThermal = PowerManager.THERMAL_STATUS_NONE
        telemetry = File(dir, "telemetry.csv").apply {
            writeText("elapsed_s,battery_pct,battery_temp_c,thermal_status,frames_seen,frames_analysed,pose_runs,frames_dropped,clips,lost_clips,pending_uploads,buffer_mb\n")
        }
        window.attributes = window.attributes.apply { screenBrightness = 0.1f } // sessions run with a dim screen
        showSessionUi(true)
        ui.post(tick)
        ui.post(fast)
        return Triple(current, images, handler)
    }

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
        show(if (rotation == 90 || rotation == 270) "Filming upright (portrait)" else "Filming sideways (landscape)")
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
        ui.removeCallbacks(fast)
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
        window.attributes = window.attributes.apply { screenBrightness = WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE }
        showSessionUi(false)
        stopReplay()
        val note = message.takeUnless { it == "Stopped." }
        showEndCard(current, saving = true, note = note)
        Thread {
            handler?.let { pose?.finish(it) }
            thread?.quitSafely()
            thread?.join(5_000)
            images?.close()
            current.close()
            File(getExternalFilesDir(null), "sessions/${current.id}/DONE").writeText(message)
            ui.post { showEndCard(current, saving = false, note = note) }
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

    /** Once a second: the telemetry row every 30 s, as before, and the status bar. */
    private val tick = object : Runnable {
        override fun run() {
            val current = session ?: return
            val elapsed = SystemClock.elapsedRealtime() - startedAt
            if (lastLogAt < 0 || elapsed - lastLogAt >= 30_000) {
                lastLogAt = elapsed
                logRow(current)
                current.refreshResult()
            }
            val thermal = getSystemService(PowerManager::class.java).currentThermalStatus
            peakThermal = max(peakThermal, thermal)
            timeText.text = clock(elapsed)
            swingsText.text = current.clipCount.let { if (it == 1) "1 swing" else "$it swings" }
            batteryText.text = "${batteryPercent()}%"
            heatDot.background = shape(heatColor(thermal), stroke = null)
            ui.postDelayed(this, 1000)
        }
    }

    /** Ten times a second: the phase strip, so a one-second swing lights it up. */
    private val fast = object : Runnable {
        override fun run() {
            if (session == null) return
            val lit = when (analyzer?.phase ?: SwingPhase.IDLE) {
                SwingPhase.IDLE -> 0
                SwingPhase.BACKSWING -> 2 // Address, Backswing
                SwingPhase.DOWNSWING -> 4 // through Top, Downswing
                SwingPhase.FOLLOW -> 5 // through Finish
            }
            phases.forEachIndexed { i, p ->
                val on = i < lit
                p.setTextColor(if (on) Look.green else Look.secondary)
                p.background = if (on) shape(Look.pale, stroke = null) else null
            }
            ui.postDelayed(this, 100)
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

    private fun batteryPercent() =
        getSystemService(BatteryManager::class.java).getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY)

    private fun batteryTempC(): Double {
        val sticky = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        return (sticky?.getIntExtra(BatteryManager.EXTRA_TEMPERATURE, 0) ?: 0) / 10.0
    }

    private fun thermalStatus() = thermalName(getSystemService(PowerManager::class.java).currentThermalStatus)

    private fun thermalName(status: Int) = when (status) {
        PowerManager.THERMAL_STATUS_NONE -> "none"
        PowerManager.THERMAL_STATUS_LIGHT -> "light"
        PowerManager.THERMAL_STATUS_MODERATE -> "moderate"
        PowerManager.THERMAL_STATUS_SEVERE -> "severe"
        PowerManager.THERMAL_STATUS_CRITICAL -> "critical"
        PowerManager.THERMAL_STATUS_EMERGENCY -> "emergency"
        PowerManager.THERMAL_STATUS_SHUTDOWN -> "shutdown"
        else -> "unknown"
    }

    /** Green for normal to moderate, amber for severe, red for critical and above. */
    private fun heatColor(status: Int) = when {
        status >= PowerManager.THERMAL_STATUS_CRITICAL -> Look.danger
        status == PowerManager.THERMAL_STATUS_SEVERE -> Look.warning
        else -> Look.green
    }

    // ---- Swing saved: card, haptic, tick, instant replay ----

    private fun swingSaved(result: SwingResult, clip: File) {
        if (session == null) return
        savedTitle.text = "Swing ${result.swingId} saved"
        val tempo = result.swing.tempo
        savedTempo.text = tempo?.let { String.format(Locale.ROOT, "Tempo ≈ %.1f : 1", it) } ?: ""
        savedTempo.visibility = if (tempo == null) View.GONE else View.VISIBLE
        savedCard.slideIn()
        ui.removeCallbacks(hideSaved)
        ui.postDelayed(hideSaved, 3000)
        if (prefs.getBoolean("haptics", true)) {
            overlay.performHapticFeedback(
                if (Build.VERSION.SDK_INT >= 30) HapticFeedbackConstants.CONFIRM else HapticFeedbackConstants.VIRTUAL_KEY,
            )
        }
        if (prefs.getBoolean("sound", true)) {
            val t = tone ?: runCatching { ToneGenerator(AudioManager.STREAM_SYSTEM, 30) }.getOrNull().also { tone = it }
            t?.startTone(ToneGenerator.TONE_PROP_BEEP, 40)
        }
        if (replayOn) playReplay(clip)
    }

    private val hideSaved = Runnable { savedCard.fadeOut() }
    private val hideReplay = Runnable { replayCard.fadeOut { stopReplay() } }

    /** Bonus B1: the saved clip loops muted at half speed for about 6 s. A newer swing replaces it. */
    private fun playReplay(clip: File) {
        stopReplay()
        val upright = sessionRotation == 90 || sessionRotation == 270
        replayCard.layoutParams = (replayCard.layoutParams as FrameLayout.LayoutParams).apply {
            width = dp(if (upright) 108 else 224)
            height = dp(if (upright) 192 else 126)
        }
        val texture = replayView.surfaceTexture ?: run {
            // The card's surface only exists once it's drawn: show it, and play when the surface arrives.
            pendingReplay = clip
            replayCard.slideIn()
            return
        }
        val surface = Surface(texture).also { replaySurface = it }
        player = MediaPlayer().apply {
            setSurface(surface)
            setVolume(0f, 0f)
            isLooping = true
            setOnPreparedListener { mp ->
                runCatching { mp.playbackParams = mp.playbackParams.setSpeed(0.5f) }
                mp.start()
                replayCard.slideIn()
                ui.removeCallbacks(hideReplay)
                ui.postDelayed(hideReplay, 6000)
            }
            setOnErrorListener { _, _, _ -> ui.post { stopReplay() }; true }
            runCatching { setDataSource(clip.path); prepareAsync() }.onFailure { ui.post { stopReplay() } }
        }
    }

    private fun stopReplay() {
        pendingReplay = null
        ui.removeCallbacks(hideReplay)
        player?.let { runCatching { it.stop() }; it.release() }
        player = null
        replaySurface?.release()
        replaySurface = null
    }

    // ---- Session card ----

    private fun showEndCard(current: CaptureSession, saving: Boolean, note: String?) {
        val swings = current.swings().filter { it.clip != null }
        val tempos = swings.mapNotNull { it.swing.tempo }
        val clipBytes = File(getExternalFilesDir(null), "sessions/${current.id}/clips").listFiles()
            ?.filter { it.name.startsWith("swing_") }?.sumOf { it.length() } ?: 0L
        endTitle.text = if (saving) "Saving session…" else "Session saved"
        endCaption.text = listOfNotNull(note, "${current.lostClips} lost".takeIf { current.lostClips > 0 }).joinToString(" · ")
        endCaption.visibility = if (endCaption.text.isEmpty()) View.GONE else View.VISIBLE
        val values = listOf(
            "${swings.size}",
            clock(current.durationMs),
            if (tempos.isEmpty()) "–" else String.format(Locale.ROOT, "%.1f : 1", tempos.average()),
            "${startBattery - batteryPercent()}%",
            thermalName(peakThermal).replaceFirstChar { it.uppercase() },
            String.format(Locale.ROOT, "%.1f MB", clipBytes / 1e6),
        )
        endStats.forEachIndexed { i, (value, _) -> value.text = values[i] }
        endStats[5].second.text = String.format(Locale.ROOT, "Clips, of %.0f MB filmed", current.totalBytes / 1e6)
        if (endScreen.visibility != View.VISIBLE) {
            endScreen.animate().cancel()
            endScreen.alpha = 1f
            endScreen.visibility = View.VISIBLE
            endCard.slideIn()
        }
    }

    private fun newSession() {
        endScreen.fadeOut { openSetup() }
        area.visibility = View.VISIBLE
        reset.visibility = if (area.hasBox) View.VISIBLE else View.GONE
    }

    /** Share as an image: draws the card, saves it to Pictures/Swing Capture, and opens the share sheet. */
    private fun shareCard() {
        val bitmap = Bitmap.createBitmap(endCard.width, endCard.height, Bitmap.Config.ARGB_8888)
        Canvas(bitmap).apply { drawColor(Look.surface); endCard.draw(this) }
        val values = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, "swing_session_${System.currentTimeMillis()}.png")
            put(MediaStore.Images.Media.MIME_TYPE, "image/png")
            put(MediaStore.Images.Media.RELATIVE_PATH, "Pictures/Swing Capture")
        }
        val uri = runCatching { contentResolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values) }.getOrNull()
            ?: return show("Couldn't save the image", Look.warning)
        contentResolver.openOutputStream(uri)?.use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
        startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).apply {
            type = "image/png"
            putExtra(Intent.EXTRA_STREAM, uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }, "Share session"))
    }

    // ---- Messages ----

    private val hideMessage = Runnable { message.fadeOut() }

    private fun show(text: String, color: Int = Look.text) {
        android.util.Log.i("SwingCapture", "ui: $text")
        message.text = text
        message.setTextColor(color)
        message.slideIn()
        ui.removeCallbacks(hideMessage)
        ui.postDelayed(hideMessage, 4000)
    }

    private fun clock(ms: Long): String {
        val s = ms / 1000
        return if (s >= 3600) String.format(Locale.ROOT, "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
        else String.format(Locale.ROOT, "%d:%02d", s / 60, s % 60)
    }

    // ---- Layout ----

    private fun showSessionUi(on: Boolean) {
        startButton.text = if (on) "Stop" else "Start"
        startButton.setTextColor(if (on) Look.green else Look.background)
        startButton.background = shape(if (on) Look.background else Look.green, stroke = if (on) Look.hairline else null)
        area.visibility = if (on) View.GONE else View.VISIBLE
        reset.visibility = if (!on && area.hasBox) View.VISIBLE else View.GONE
        gear.visibility = if (on) View.GONE else View.VISIBLE
        if (on) {
            hint.visibility = View.GONE
            status.slideIn()
            phaseStrip.slideIn()
        } else {
            status.visibility = View.GONE
            phaseStrip.visibility = View.GONE
            savedCard.visibility = View.GONE
            replayCard.visibility = View.GONE
        }
    }

    private fun hideSystemBars() = runCatching { // full screen is cosmetic; never let it stop the app
        if (Build.VERSION.SDK_INT >= 30) {
            window.setDecorFitsSystemWindows(false)
            window.insetsController?.let {
                it.hide(WindowInsets.Type.systemBars())
                it.systemBarsBehavior = android.view.WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            }
        } else {
            @Suppress("DEPRECATION")
            window.decorView.systemUiVisibility = View.SYSTEM_UI_FLAG_FULLSCREEN or View.SYSTEM_UI_FLAG_HIDE_NAVIGATION or
                View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY or View.SYSTEM_UI_FLAG_LAYOUT_STABLE
        }
    }

    private fun buildUi() {
        val wrap = ViewGroup.LayoutParams.WRAP_CONTENT
        val match = ViewGroup.LayoutParams.MATCH_PARENT

        preview = TextureView(this)
        preview.surfaceTextureListener = object : TextureView.SurfaceTextureListener {
            override fun onSurfaceTextureAvailable(t: SurfaceTexture, w: Int, h: Int) = openSetup()
            override fun onSurfaceTextureSizeChanged(t: SurfaceTexture, w: Int, h: Int) = Unit
            override fun onSurfaceTextureDestroyed(t: SurfaceTexture) = true
            override fun onSurfaceTextureUpdated(t: SurfaceTexture) = Unit
        }
        area = AreaOverlay(this) { reset.visibility = if (it) View.VISIBLE else View.GONE }
        val stage = AspectFrame(this).apply {
            addView(preview, frame(match, match, Gravity.CENTER))
            addView(area, frame(match, match, Gravity.CENTER))
        }

        overlay = FrameLayout(this)
        val margin = dp(20)

        hint = pill("Looking for the golfer…").apply { visibility = View.GONE }
        overlay.addView(hint, frame(wrap, wrap, Gravity.TOP or Gravity.CENTER_HORIZONTAL))

        timeText = label(15f, bold = true, numbers = true)
        swingsText = label(15f, numbers = true)
        batteryText = label(15f, Look.secondary, numbers = true)
        heatDot = View(this)
        fun dotSep() = label(15f, Look.secondary).apply { text = "·"; setPadding(dp(10), 0, dp(10), 0) }
        status = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = shape(Look.glass)
            setPadding(dp(18), dp(10), dp(18), dp(10))
            addView(timeText)
            addView(dotSep())
            addView(swingsText)
            addView(dotSep())
            addView(batteryText)
            addView(View(context), LinearLayout.LayoutParams(dp(10), 1))
            addView(heatDot, LinearLayout.LayoutParams(dp(10), dp(10)))
            visibility = View.GONE
            setOnLongClickListener { if (camera != null) { session?.saveTestClip(); show("Test clip saved (last 3 s)") }; true }
        }
        overlay.addView(status, frame(wrap, wrap, Gravity.TOP or Gravity.CENTER_HORIZONTAL))

        message = pill("").apply { visibility = View.GONE; textSize = 13f }
        overlay.addView(message, frame(wrap, wrap, Gravity.TOP or Gravity.CENTER_HORIZONTAL).apply { topMargin = dp(52) })

        gear = FrameLayout(this).apply {
            background = shape(Look.glass)
            addView(GearIcon(context), frame(match, match, Gravity.CENTER))
            contentDescription = "Settings"
            setOnClickListener { openSheet() }
        }
        overlay.addView(gear, frame(dp(44), dp(44), Gravity.TOP or Gravity.END))

        reset = pill("Reset").apply {
            textSize = 13f
            visibility = View.GONE
            setOnClickListener { area.clear() }
        }
        overlay.addView(reset, frame(wrap, wrap, Gravity.TOP or Gravity.START))

        startButton = label(17f, Look.background, bold = true).apply {
            text = "Start"
            gravity = Gravity.CENTER
            background = shape(Look.green, stroke = null)
            setOnClickListener { onStartPressed() }
        }
        overlay.addView(startButton, frame(dp(76), dp(76), Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL))

        phases = listOf("Address", "Backswing", "Top", "Downswing", "Finish").map {
            label(13f, Look.secondary).apply {
                text = it
                setPadding(dp(12), dp(6), dp(12), dp(6))
            }
        }
        phaseStrip = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            background = shape(Look.glass)
            setPadding(dp(4), dp(4), dp(4), dp(4))
            phases.forEach { addView(it) }
            visibility = View.GONE
        }
        overlay.addView(phaseStrip, frame(wrap, wrap, Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL).apply { bottomMargin = dp(92) })

        savedTitle = label(20f, bold = true)
        savedTempo = label(15f, Look.green, numbers = true).apply { setPadding(0, dp(6), 0, 0) }
        savedCard = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = shape(Look.background, 16)
            setPadding(dp(20), dp(16), dp(20), dp(16))
            addView(savedTitle)
            addView(savedTempo)
            visibility = View.GONE
        }
        overlay.addView(savedCard, frame(wrap, wrap, Gravity.BOTTOM or Gravity.START))

        replayView = TextureView(this).apply {
            surfaceTextureListener = object : TextureView.SurfaceTextureListener {
                override fun onSurfaceTextureAvailable(t: SurfaceTexture, w: Int, h: Int) { pendingReplay?.let { playReplay(it) } }
                override fun onSurfaceTextureSizeChanged(t: SurfaceTexture, w: Int, h: Int) = Unit
                override fun onSurfaceTextureDestroyed(t: SurfaceTexture): Boolean { stopReplay(); return true }
                override fun onSurfaceTextureUpdated(t: SurfaceTexture) = Unit
            }
        }
        replayCard = FrameLayout(this).apply {
            background = shape(Look.background, 16)
            outlineProvider = object : ViewOutlineProvider() {
                override fun getOutline(v: View, o: Outline) = o.setRoundRect(0, 0, v.width, v.height, dp(16).toFloat())
            }
            clipToOutline = true
            addView(replayView, frame(match, match, Gravity.CENTER))
            visibility = View.GONE
        }
        overlay.addView(replayCard, frame(dp(224), dp(126), Gravity.TOP or Gravity.START).apply { topMargin = dp(56) })

        endScreen = buildEndScreen()
        sheet = buildSheet()
        val layer = FrameLayout(this).apply {
            setBackgroundColor(Color.BLACK)
            addView(stage, frame(match, match, Gravity.CENTER))
            addView(this@MainActivity.overlay, frame(match, match, Gravity.CENTER))
            addView(endScreen, frame(match, match, Gravity.CENTER))
            addView(sheet, frame(match, match, Gravity.CENTER))
        }
        layer.setOnApplyWindowInsetsListener { _, insets ->
            val (l, t, r, b) = if (Build.VERSION.SDK_INT >= 30) {
                insets.getInsetsIgnoringVisibility(WindowInsets.Type.displayCutout())
                    .let { listOf(it.left, it.top, it.right, it.bottom) }
            } else {
                @Suppress("DEPRECATION")
                listOf(insets.systemWindowInsetLeft, insets.systemWindowInsetTop, insets.systemWindowInsetRight, insets.systemWindowInsetBottom)
            }
            overlay.setPadding(max(l, margin), max(t, margin), max(r, margin), max(b, margin))
            insets
        }
        setContentView(layer)
    }

    private fun buildEndScreen(): FrameLayout {
        endTitle = label(22f, bold = true).apply { text = "Session saved" }
        endCaption = label(13f, Look.secondary).apply { setPadding(0, dp(6), 0, 0) }
        val names = listOf("Swings", "Duration", "Average tempo", "Battery used", "Peak heat", "Clips")
        endStats = names.map { name ->
            label(34f, if (name == "Swings") Look.green else Look.text, bold = true, numbers = true) to
                label(13f, Look.secondary).apply { text = name; setPadding(0, dp(4), 0, 0) }
        }
        val grid = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(0, dp(20), 0, 0)
            for (row in 0 until 2) {
                addView(LinearLayout(context).apply {
                    orientation = LinearLayout.HORIZONTAL
                    for (col in 0 until 3) {
                        val (value, name) = endStats[row * 3 + col]
                        addView(LinearLayout(context).apply {
                            orientation = LinearLayout.VERTICAL
                            setPadding(0, 0, dp(16), dp(16))
                            addView(value)
                            addView(name)
                        }, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
                    }
                })
            }
        }
        endCard = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = shape(Look.background, 16)
            setPadding(dp(24), dp(22), dp(24), dp(8))
            addView(label(13f, Look.green, bold = true).apply { text = "Swing Capture" })
            addView(View(context), LinearLayout.LayoutParams(1, dp(8)))
            addView(endTitle)
            addView(endCaption)
            addView(grid)
        }
        val share = pill("Share", Look.background, Look.green).apply { setOnClickListener { shareCard() } }
        val again = pill("New session", Look.green, Look.background).apply {
            background = shape(Look.green, stroke = null)
            setOnClickListener { newSession() }
        }
        val buttons = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.END
            addView(share)
            addView(View(context), LinearLayout.LayoutParams(dp(12), 1))
            addView(again)
        }
        val column = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            addView(endCard)
            addView(buttons, LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT).apply { topMargin = dp(16) })
        }
        return FrameLayout(this).apply {
            setBackgroundColor(Look.surface)
            visibility = View.GONE
            isClickable = true // nothing under it reacts while it's up
            // Scrolls on a short landscape screen rather than cutting the buttons off.
            addView(android.widget.ScrollView(context).apply {
                isFillViewport = true
                addView(FrameLayout(context).apply {
                    addView(column, frame(dp(520), ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.CENTER))
                    setPadding(0, dp(16), 0, dp(16))
                })
            }, frame(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT, Gravity.CENTER))
        }
    }

    private fun buildSheet(): FrameLayout {
        val (thumb, track) = greenSwitchColors()
        fun row(name: String, end: View) = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, dp(12), 0, dp(12))
            addView(label(17f).apply { text = name }, LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f))
            addView(end)
        }
        fun toggle(key: String) = Switch(this).apply {
            isChecked = prefs.getBoolean(key, true)
            thumbTintList = thumb
            trackTintList = track
            setOnCheckedChangeListener { _, on -> prefs.edit().putBoolean(key, on).apply() }
        }
        fun line() = View(this).apply { setBackgroundColor(Look.hairline) }
        val content = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = shape(Look.background, 16)
            setPadding(dp(24), dp(20), dp(24), dp(12))
            isClickable = true
            addView(label(20f, bold = true).apply { text = "Settings"; setPadding(0, 0, 0, dp(8)) })
            addView(row("Sound", toggle("sound")))
            addView(line(), LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 1))
            addView(row("Haptics", toggle("haptics")))
            addView(line(), LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, 1))
            addView(row("Hitting area", pill("Reset", Look.surface, Look.green).apply {
                textSize = 13f
                setOnClickListener { area.clear(); show("Hitting area cleared: the whole frame is used") }
            }))
        }
        return FrameLayout(this).apply {
            setBackgroundColor(Color.argb(90, 20, 20, 20))
            visibility = View.GONE
            setOnClickListener { fadeOut() }
            addView(content, frame(dp(420), ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL).apply {
                bottomMargin = dp(16)
            })
        }
    }

    private fun openSheet() {
        sheet.animate().cancel()
        sheet.alpha = 1f
        sheet.visibility = View.VISIBLE
        sheet.getChildAt(0).slideIn()
    }
}

/** Drag on the preview to mark the hitting area. Nothing drawn means the whole frame. */
private class AreaOverlay(context: Context, private val changed: (Boolean) -> Unit) : View(context) {
    private val stroke = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Look.green
        style = Paint.Style.STROKE
        strokeWidth = context.dp(2).toFloat()
    }
    private val fill = Paint().apply { color = Color.argb(36, 31, 107, 71) }
    private val corner = context.dp(12).toFloat()
    private val tag = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = Look.background
        textSize = context.dp(13).toFloat()
        typeface = Look.semibold
    }
    private val tagBack = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Look.green }
    private var x0 = 0f
    private var y0 = 0f
    private var x1 = 0f
    private var y1 = 0f

    val hasBox get() = roi() != Roi()

    fun roi(): Roi {
        val w = kotlin.math.abs(x1 - x0) / max(1, width)
        val h = kotlin.math.abs(y1 - y0) / max(1, height)
        if (w < 0.1f || h < 0.1f) return Roi()
        return Roi(min(x0, x1).toDouble() / width, min(y0, y1).toDouble() / height, w.toDouble(), h.toDouble())
    }

    fun clear() {
        x0 = 0f; y0 = 0f; x1 = 0f; y1 = 0f
        invalidate()
        changed(false)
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
        if (event.action == MotionEvent.ACTION_UP) changed(hasBox)
        return true
    }

    override fun onDraw(canvas: Canvas) {
        if (x0 == x1 && y0 == y1) return
        val box = RectF(min(x0, x1), min(y0, y1), max(x0, x1), max(y0, y1))
        canvas.drawRoundRect(box, corner, corner, fill)
        canvas.drawRoundRect(box, corner, corner, stroke)
        if (!hasBox) return
        val text = "Hitting area"
        val pad = context.dp(8).toFloat()
        val w = tag.measureText(text) + pad * 2
        val h = tag.textSize + pad * 1.2f
        val tagBox = RectF(box.left + pad, box.top + pad, box.left + pad + w, box.top + pad + h)
        canvas.drawRoundRect(tagBox, h / 2, h / 2, tagBack)
        canvas.drawText(text, tagBox.left + pad, tagBox.bottom - pad * 0.75f, tag)
    }
}
