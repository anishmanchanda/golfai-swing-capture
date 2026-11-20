package golfai.capture

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Matrix
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.os.Handler
import android.os.HandlerThread
import android.os.Looper
import android.view.Surface
import android.view.TextureView
import com.google.mediapipe.framework.image.BitmapImageBuilder
import com.google.mediapipe.tasks.core.BaseOptions
import com.google.mediapipe.tasks.vision.core.RunningMode
import com.google.mediapipe.tasks.vision.poselandmarker.PoseLandmarker

/**
 * The camera before Start: preview only, plus the setup helper. Twice a second it copies a small frame off the
 * preview and runs pose on it, only to say whether the golfer and their feet are in frame. It never feeds the swing
 * rule and is closed before CameraSource opens, so the session's camera path is unchanged.
 */
class SetupCamera(
    private val context: Context,
    private val view: TextureView,
    private val extraTurn: () -> Int, // degrees to turn the preview clockwise so the golfer stands upright
    private val onHint: (Hint) -> Unit, // called on the main thread
) {
    enum class Hint { LOOKING, FEET, READY }

    private val main = Handler(Looper.getMainLooper())
    private val thread = HandlerThread("setup").apply { start() }
    private val handler = Handler(thread.looper)
    private var camera: CameraDevice? = null
    private var capture: CameraCaptureSession? = null
    private var surface: Surface? = null
    private var landmarker: PoseLandmarker? = null
    private var closed: (() -> Unit)? = null
    @Volatile private var stopping = false
    @Volatile private var busy = false

    @SuppressLint("MissingPermission") // MainActivity asks first
    fun start(retries: Int = 4) {
        if (stopping) return
        val texture = view.surfaceTexture ?: return
        val manager = context.getSystemService(CameraManager::class.java)
        val id = manager.cameraIdList.firstOrNull {
            manager.getCameraCharacteristics(it).get(CameraCharacteristics.LENS_FACING) == CameraCharacteristics.LENS_FACING_BACK
        } ?: return
        texture.setDefaultBufferSize(1920, 1080) // what CameraSource shows, so the framing doesn't jump at Start
        surface?.release()
        val target = Surface(texture).also { surface = it }
        runCatching { open(manager, id, target, retries) } // a refused open leaves no preview; Start still works
    }

    @SuppressLint("MissingPermission")
    private fun open(manager: CameraManager, id: String, target: Surface, retries: Int) {
        manager.openCamera(id, object : CameraDevice.StateCallback() {
            override fun onOpened(device: CameraDevice) {
                camera = device
                if (stopping) return device.close()
                @Suppress("DEPRECATION")
                device.createCaptureSession(listOf(target), object : CameraCaptureSession.StateCallback() {
                    override fun onConfigured(s: CameraCaptureSession) {
                        if (stopping) return
                        capture = s
                        runCatching {
                            s.setRepeatingRequest(
                                device.createCaptureRequest(CameraDevice.TEMPLATE_PREVIEW).apply { addTarget(target) }.build(), null, handler,
                            )
                        }
                        main.postDelayed(sample, 800)
                    }
                    override fun onConfigureFailed(s: CameraCaptureSession) = Unit // no preview; Start still works
                }, handler)
            }
            override fun onClosed(device: CameraDevice) {
                camera = null
                if (stopping) finishClose()
            }
            override fun onDisconnected(device: CameraDevice) = device.close()
            override fun onError(device: CameraDevice, error: Int) {
                device.close()
                // The session camera can still be letting go just after Stop: try again shortly.
                if (error == ERROR_CAMERA_IN_USE && retries > 0 && !stopping) main.postDelayed({ start(retries - 1) }, 500)
            }
        }, handler)
    }

    /** Closes the camera, then calls [then] on the main thread once it has really let go. */
    fun stop(then: () -> Unit) {
        stopping = true
        main.removeCallbacks(sample)
        closed = then
        handler.post {
            runCatching { capture?.close() }
            val device = camera
            if (device == null) finishClose() else device.close() // onClosed calls finishClose
        }
    }

    private fun finishClose() {
        surface?.release() // the Surface only; CameraSource reuses the same SurfaceTexture
        surface = null
        landmarker?.close()
        landmarker = null
        thread.quitSafely()
        val then = closed ?: return
        closed = null
        main.post(then)
    }

    private val sample = object : Runnable {
        override fun run() {
            if (stopping) return
            main.postDelayed(this, 500)
            if (busy) return
            val small = view.getBitmap(320, 180) ?: return
            busy = true
            val turn = extraTurn()
            handler.post {
                val hint = runCatching { judge(upright(small, turn)) }.getOrDefault(Hint.LOOKING)
                busy = false
                main.post { if (!stopping) onHint(hint) }
            }
        }
    }

    private fun judge(frame: Bitmap): Hint {
        val pose = (landmarker ?: PoseLandmarker.createFromOptions(
            context,
            PoseLandmarker.PoseLandmarkerOptions.builder()
                .setBaseOptions(BaseOptions.builder().setModelAssetPath("pose_landmarker_lite.task").build())
                .setRunningMode(RunningMode.IMAGE)
                .setNumPoses(1)
                .build(),
        ).also { landmarker = it }).detect(BitmapImageBuilder(frame).build()).landmarks().firstOrNull() ?: return Hint.LOOKING
        fun seen(i: Int) = pose[i].visibility().orElse(0f) >= 0.5f && pose[i].y() in 0f..1f && pose[i].x() in 0f..1f
        if (!listOf(11, 12, 23, 24).all(::seen)) return Hint.LOOKING // shoulders and hips, as PoseAnalyzer needs
        return if (seen(27) && seen(28)) Hint.READY else Hint.FEET // both ankles
    }

    private fun upright(b: Bitmap, degrees: Int): Bitmap =
        if (degrees % 360 == 0) b else Bitmap.createBitmap(b, 0, 0, b.width, b.height, Matrix().apply { postRotate(degrees.toFloat()) }, true)
}
