package golfai.capture

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Matrix
import android.media.Image
import android.media.ImageReader
import android.os.Handler
import com.google.mediapipe.framework.image.BitmapImageBuilder
import com.google.mediapipe.tasks.components.containers.NormalizedLandmark
import com.google.mediapipe.tasks.core.BaseOptions
import com.google.mediapipe.tasks.vision.core.ImageProcessingOptions
import com.google.mediapipe.tasks.vision.core.RunningMode
import com.google.mediapipe.tasks.vision.poselandmarker.PoseLandmarker
import golfai.MotionGate
import golfai.PoseFrame
import golfai.PoseScheduler
import golfai.Pt
import golfai.Roi
import golfai.Settings
import golfai.SwingDetector

/**
 * Takes the newest analysis frame and drops older ones, as a live camera would: when pose is
 * slower than the video, frames are lost, and that loss shows up in the numbers.
 */
class PoseAnalyzer(
    context: Context,
    private val session: CaptureSession,
    private val roi: Roi,
    private val rotation: Int, // degrees to turn each frame clockwise so it's upright
    private val poseLog: java.io.Writer? = null, // same columns as tools/extract_pose.py, for comparing with the laptop
    settings: Settings = Settings(),
) {
    private val minVisibility = 0.5f // same rule as tools/extract_pose.py
    private val sensorRoi = roi.inSensorFrame(rotation)
    // Frames are turned upright here (see upright()), not by MediaPipe: with a rotation option MediaPipe returned
    // landmarks that didn't land on the golfer for a 90-degree file on the vivo V2040 (results/android-upright).
    private val turn = ImageProcessingOptions.builder().setRotationDegrees(0).build()
    private var uprightBitmap: Bitmap? = null
    private val turnMatrix = Matrix()
    private val gate = MotionGate()
    private val scheduler = PoseScheduler(settings)
    private val detector = SwingDetector(settings)
    private val landmarker = PoseLandmarker.createFromOptions(
        context,
        PoseLandmarker.PoseLandmarkerOptions.builder()
            .setBaseOptions(BaseOptions.builder().setModelAssetPath("pose_landmarker_lite.task").build())
            .setRunningMode(RunningMode.VIDEO)
            .setNumPoses(1)
            .build(),
    )
    private var bitmap: Bitmap? = null
    private var pixels = IntArray(0)
    private var lastT = -1L

    /** The rule's live phase, for the UI's phase strip. Written on the analysis thread after each frame. */
    @Volatile var phase = golfai.SwingPhase.IDLE
        private set

    @Volatile var framesAnalysed = 0L
        private set

    fun attach(reader: ImageReader, handler: Handler) {
        reader.setOnImageAvailableListener({ r ->
            r.acquireLatestImage()?.use { process(it) }
        }, handler)
    }

    /** Average milliseconds per pose run, split by stage, so a slow pipeline can be diagnosed. */
    val timings: String
        get() = if (session.poseRuns == 0L) "no pose runs" else
            "bitmap ${bitmapNs / session.poseRuns / 1_000_000} ms, pose ${poseNs / session.poseRuns / 1_000_000} ms"
    private var bitmapNs = 0L
    private var poseNs = 0L

    private fun process(image: Image) {
        val t = session.timeMs(image.timestamp) ?: return
        if (t <= lastT) return
        framesAnalysed++
        val motion = gate.update(smallLuma(image))
        if (!scheduler.shouldRun(t, motion, detector.active)) return
        lastT = t

        val started = System.nanoTime()
        val input = upright(toBitmap(image))
        val converted = System.nanoTime()
        val pose = landmarker.detectForVideo(BitmapImageBuilder(input).build(), turn, t).landmarks().firstOrNull()
        bitmapNs += converted - started
        poseNs += System.nanoTime() - converted
        session.poseRuns++
        val quarterTurn = rotation == 90 || rotation == 270
        val frame = pose?.let {
            toFrame(t, it, if (quarterTurn) image.height else image.width, if (quarterTurn) image.width else image.height)
        } ?: return
        (if (quarterTurn) image.height else image.width).toDouble().let { w -> session.onPose(t, frame.hips.x / w, frame.hips.y / w, frame.torso / w) }
        poseLog?.appendLine(
            listOf(frame.leftWrist, frame.rightWrist, frame.leftShoulder, frame.rightShoulder, frame.leftHip, frame.rightHip)
                .joinToString(",", "$t,") { "${it.x},${it.y}" },
        )
        detector.onFrame(frame)?.let(session::onSwing)
        phase = detector.phase
    }

    /** Call when the source has stopped, so a swing still in its follow-through isn't lost. */
    fun finish(handler: Handler) {
        handler.post {
            detector.flush()?.let(session::onSwing)
            landmarker.close()
            poseLog?.close()
        }
    }

    private fun toFrame(t: Long, marks: List<NormalizedLandmark>, width: Int, height: Int): PoseFrame? {
        // Wrists aren't filtered: in a grip one hides the other, so low visibility is normal.
        val torsoSeen = listOf(11, 12, 23, 24).all { marks[it].visibility().orElse(0f) >= minVisibility }
        if (!torsoSeen) return null
        fun point(i: Int) = Pt(
            (roi.x + marks[i].x() * roi.w) * width,
            (roi.y + marks[i].y() * roi.h) * height,
        )
        return PoseFrame(t, point(15), point(16), point(11), point(12), point(23), point(24))
    }

    /** A 64x36 greyscale sample of the hitting area for the motion check. */
    private fun smallLuma(image: Image): ByteArray {
        val plane = image.planes[0]
        val data = plane.buffer
        val left = (sensorRoi.x * image.width).toInt()
        val top = (sensorRoi.y * image.height).toInt()
        val cropW = (sensorRoi.w * image.width).toInt().coerceAtLeast(1)
        val cropH = (sensorRoi.h * image.height).toInt().coerceAtLeast(1)
        val out = ByteArray(64 * 36)
        for (row in 0 until 36) {
            val y = top + row * cropH / 36
            for (col in 0 until 64) {
                val x = left + col * cropW / 64
                out[row * 64 + col] = data.get(y * plane.rowStride + x * plane.pixelStride)
            }
        }
        return out
    }

    private fun toBitmap(image: Image): Bitmap {
        val left = (sensorRoi.x * image.width).toInt() and 1.inv()
        val top = (sensorRoi.y * image.height).toInt() and 1.inv()
        val width = (sensorRoi.w * image.width).toInt().coerceIn(2, image.width - left)
        val height = (sensorRoi.h * image.height).toInt().coerceIn(2, image.height - top)
        if (bitmap?.width != width || bitmap?.height != height) {
            bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            pixels = IntArray(width * height)
        }
        val (yPlane, uPlane, vPlane) = image.planes
        // Reading a ByteBuffer one value at a time took 79 ms a frame on the emulator: copy in bulk first.
        val yData = bulk(yPlane.buffer, 0)
        val uData = bulk(uPlane.buffer, 1)
        val vData = bulk(vPlane.buffer, 2)
        val yStride = yPlane.pixelStride
        val uStride = uPlane.pixelStride
        val vStride = vPlane.pixelStride
        var out = 0
        for (row in top until top + height) {
            val yRow = row * yPlane.rowStride
            val uRow = (row / 2) * uPlane.rowStride
            val vRow = (row / 2) * vPlane.rowStride
            for (col in left until left + width) {
                val luma = yData[yRow + col * yStride].toInt() and 0xFF
                val half = col / 2
                val u = (uData[uRow + half * uStride].toInt() and 0xFF) - 128
                val v = (vData[vRow + half * vStride].toInt() and 0xFF) - 128
                val red = luma + (1436 * v shr 10)
                val green = luma - (352 * u + 731 * v shr 10)
                val blue = luma + (1815 * u shr 10)
                pixels[out++] = (0xFF shl 24) or (clamp(red) shl 16) or (clamp(green) shl 8) or clamp(blue)
            }
        }
        return bitmap!!.apply { setPixels(pixels, 0, width, 0, 0, width, height) }
    }

    /** The hitting-area crop turned [rotation] degrees clockwise, so pose sees the golfer upright. */
    private fun upright(crop: Bitmap): Bitmap {
        if (rotation == 0) return crop
        val quarter = rotation == 90 || rotation == 270
        val w = if (quarter) crop.height else crop.width
        val h = if (quarter) crop.width else crop.height
        val out = uprightBitmap?.takeIf { it.width == w && it.height == h }
            ?: Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888).also { uprightBitmap = it }
        turnMatrix.reset()
        turnMatrix.postRotate(rotation.toFloat()) // clockwise on screen coordinates
        when (rotation) {
            90 -> turnMatrix.postTranslate(crop.height.toFloat(), 0f)
            180 -> turnMatrix.postTranslate(crop.width.toFloat(), crop.height.toFloat())
            270 -> turnMatrix.postTranslate(0f, crop.width.toFloat())
        }
        Canvas(out).drawBitmap(crop, turnMatrix, null)
        return out
    }

    private val planeCopies = arrayOfNulls<ByteArray>(3)

    private fun bulk(buffer: java.nio.ByteBuffer, plane: Int): ByteArray {
        val size = buffer.remaining()
        val copy = planeCopies[plane]?.takeIf { it.size == size } ?: ByteArray(size).also { planeCopies[plane] = it }
        buffer.duplicate().get(copy)
        return copy
    }

    private fun clamp(value: Int) = if (value < 0) 0 else if (value > 255) 255 else value
}
