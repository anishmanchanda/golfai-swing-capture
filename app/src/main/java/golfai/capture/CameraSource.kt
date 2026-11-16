package golfai.capture

import android.annotation.SuppressLint
import android.content.Context
import android.graphics.SurfaceTexture
import android.hardware.camera2.CameraCaptureSession
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraDevice
import android.hardware.camera2.CameraManager
import android.hardware.camera2.CaptureRequest
import android.media.ImageReader
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.os.Handler
import android.os.HandlerThread
import android.util.Range
import android.view.Surface

/**
 * Live camera: one stream to the encoder (the clips), one small stream to pose, one to the preview.
 * Not every phone accepts all three at once; onError reports it, and only a real phone can tell us.
 */
class CameraSource(
    private val context: Context,
    private val session: CaptureSession,
    private val reader: ImageReader,
    private val preview: SurfaceTexture?,
    // Which streams the camera feeds, to find what the vivo's camera clips need (they decoded to noise on 15 Nov):
    // "all" = encoder + pose + 1080p preview, "smallpreview" = the same with a 720p preview, "nopreview" = encoder + pose.
    private val streams: String = "all",
    private val onError: (String) -> Unit,
) {
    private val width = 1920
    private val height = 1080
    private val fps = 30
    private val bitrate = 10_000_000
    private val keyframeSeconds = 1 // DESIGN.md D5 compares this with shorter intervals

    private var camera: CameraDevice? = null
    private var capture: CameraCaptureSession? = null
    private var encoder: MediaCodec? = null
    @Volatile private var stopped = false

    // Its own thread: if pose shared it, every pose run would stall the encoder and lose video.
    private val thread = HandlerThread("camera").apply { start() }
    private val handler = Handler(thread.looper)

    private val encoderCallback = object : MediaCodec.Callback() {
        override fun onInputBufferAvailable(codec: MediaCodec, index: Int) = Unit // input comes from the surface

        override fun onOutputBufferAvailable(codec: MediaCodec, index: Int, info: MediaCodec.BufferInfo) {
            if (stopped) return
            val isConfig = info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0
            if (!isConfig && info.size > 0) {
                val data = ByteArray(info.size)
                codec.getOutputBuffer(index)?.apply {
                    position(info.offset)
                    get(data)
                }
                session.onSample(info.presentationTimeUs, info.flags and MediaCodec.BUFFER_FLAG_KEY_FRAME != 0, data)
            }
            codec.releaseOutputBuffer(index, false)
        }

        override fun onOutputFormatChanged(codec: MediaCodec, format: MediaFormat) = session.onFormat(format)
        override fun onError(codec: MediaCodec, e: MediaCodec.CodecException) = onError("Encoder error: ${e.message}")
    }

    @SuppressLint("MissingPermission") // MainActivity asks before starting
    fun start() {
        val manager = context.getSystemService(CameraManager::class.java)
        val cameraId = manager.cameraIdList.firstOrNull {
            manager.getCameraCharacteristics(it).get(CameraCharacteristics.LENS_FACING) ==
                CameraCharacteristics.LENS_FACING_BACK
        } ?: return onError("No back camera found.")

        val ranges = manager.getCameraCharacteristics(cameraId)
            .get(CameraCharacteristics.CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES).orEmpty()
        val range = Range(fps, fps)
        if (range !in ranges) return onError("${height}p$fps isn't offered. Available: ${ranges.joinToString()}")

        val codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
        codec.setCallback(encoderCallback, handler)
        codec.configure(
            MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, width, height).apply {
                setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatSurface)
                setInteger(MediaFormat.KEY_BIT_RATE, bitrate)
                setInteger(MediaFormat.KEY_FRAME_RATE, fps)
                setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, keyframeSeconds)
            },
            null, null, MediaCodec.CONFIGURE_FLAG_ENCODE,
        )
        val encoderSurface = codec.createInputSurface()
        codec.start()
        encoder = codec

        val shown = preview.takeIf { streams != "nopreview" }
        if (streams == "smallpreview") shown?.setDefaultBufferSize(1280, 720) else shown?.setDefaultBufferSize(width, height)
        val targets = listOfNotNull(encoderSurface, reader.surface, shown?.let { Surface(it) })
        val level = manager.getCameraCharacteristics(cameraId).get(CameraCharacteristics.INFO_SUPPORTED_HARDWARE_LEVEL)
        android.util.Log.i("SwingCapture", "camera streams=$streams targets=${targets.size} hardware_level=$level encoder=${codec.name}")

        manager.openCamera(cameraId, object : CameraDevice.StateCallback() {
            override fun onOpened(device: CameraDevice) {
                camera = device
                @Suppress("DEPRECATION") // the replacement needs more code and adds nothing here
                device.createCaptureSession(targets, object : CameraCaptureSession.StateCallback() {
                    override fun onConfigured(s: CameraCaptureSession) {
                        capture = s
                        val request = device.createCaptureRequest(CameraDevice.TEMPLATE_RECORD).apply {
                            targets.forEach { addTarget(it) }
                            set(CaptureRequest.CONTROL_AE_TARGET_FPS_RANGE, range)
                        }.build()
                        s.setRepeatingRequest(request, null, handler)
                    }

                    override fun onConfigureFailed(s: CameraCaptureSession) =
                        onError("This phone refused encoder + analysis + preview at ${height}p$fps.")
                }, handler)
            }

            override fun onDisconnected(device: CameraDevice) = device.close()
            override fun onError(device: CameraDevice, error: Int) {
                device.close()
                onError("Camera error $error")
            }
        }, handler)
    }

    /** Runs on the camera thread, so the encoder can't be stopped in the middle of a callback. */
    fun stop() {
        handler.post {
            stopped = true
            runCatching { capture?.close() }
            runCatching { camera?.close() }
            runCatching { encoder?.stop() }
            runCatching { encoder?.release() }
            thread.quitSafely()
        }
    }
}
