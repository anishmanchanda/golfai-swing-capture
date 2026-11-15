package golfai.capture

import android.content.Context
import android.media.Image
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaExtractor
import android.media.MediaFormat
import android.util.Log
import golfai.NetEvents
import golfai.SwingNetEvents
import org.tensorflow.lite.Interpreter
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.floor
import kotlin.math.roundToInt

/**
 * Experimental: SwingNet (v6) on a saved clip, after the swing, for the 8 event times. Only exists when the APK was
 * built with swingnet_cnn.tflite and swingnet_seq.bin in its assets (tools/swingnet_export.py; not in git, CC BY-NC 4.0).
 * It decodes the clip, cuts the same 160x160 square around the golfer as tools/swingnet_propose.py, runs the image
 * layers on each frame and hands the features to [SwingNetEvents]. Its cost on a phone is what this is here to measure.
 */
class SwingNetRunner private constructor(private val interpreter: Interpreter, private val seq: SwingNetEvents) {
    private val input = ByteBuffer.allocateDirect(3 * SIZE * SIZE * 4).order(ByteOrder.nativeOrder())
    private val floats = input.asFloatBuffer()
    private val output = Array(1) { FloatArray(SwingNetEvents.IN) }
    private val planes = arrayOfNulls<ByteArray>(3)

    /**
     * [timesMs] is each clip frame's time from the start of the session, in order. [box] is the square around the
     * golfer (left, top, side) in units of the upright frame's width, or null to squash the whole frame.
     * [rotation] is how far the stored frames must turn clockwise to be upright.
     */
    fun run(clip: File, timesMs: List<Long>, box: DoubleArray?, rotation: Int): NetEvents {
        val started = System.nanoTime()
        var cnnNs = 0L
        val feats = ArrayList<FloatArray>()
        var error: String? = null
        try {
            decode(clip) { image ->
                fill(image, box, rotation)
                val t = System.nanoTime()
                interpreter.run(input.rewind(), output)
                cnnNs += System.nanoTime() - t
                feats.add(output[0].copyOf())
            }
        } catch (e: Exception) {
            Log.e("SwingCapture", "SwingNet couldn't read ${clip.name}", e)
            error = e.toString()
        }
        val decoded = System.nanoTime()
        val n = minOf(feats.size, timesMs.size)
        if (error == null && feats.size != timesMs.size) Log.w("SwingCapture", "${clip.name}: ${feats.size} frames decoded, ${timesMs.size} written")
        if (error == null && (n < 8 || timesMs[n - 1] <= timesMs[0])) error = "only $n frames"
        val events = if (error == null) {
            val fps = (n - 1) * 1000.0 / (timesMs[n - 1] - timesMs[0])
            seq.events(feats.subList(0, n).toTypedArray(), fps).map { timesMs[it] }
        } else null
        val done = System.nanoTime()
        return NetEvents(events, n, (decoded - started - cnnNs) / 1_000_000, cnnNs / 1_000_000, (done - decoded) / 1_000_000, error)
    }

    /** Decodes every frame of the clip in order, handing each to [onFrame] as stored (not turned upright). */
    private fun decode(clip: File, onFrame: (Image) -> Unit) {
        val extractor = MediaExtractor()
        var codec: MediaCodec? = null
        try {
            extractor.setDataSource(clip.path)
            val track = (0 until extractor.trackCount).first { extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)!!.startsWith("video/") }
            extractor.selectTrack(track)
            val format = extractor.getTrackFormat(track)
            format.setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible)
            codec = MediaCodec.createDecoderByType(format.getString(MediaFormat.KEY_MIME)!!)
            codec.configure(format, null, null, 0)
            codec.start()
            val info = MediaCodec.BufferInfo()
            var inputDone = false
            while (true) {
                if (!inputDone) {
                    val i = codec.dequeueInputBuffer(10_000)
                    if (i >= 0) {
                        val size = extractor.readSampleData(codec.getInputBuffer(i)!!, 0)
                        if (size < 0) {
                            codec.queueInputBuffer(i, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            inputDone = true
                        } else {
                            codec.queueInputBuffer(i, 0, size, extractor.sampleTime, 0)
                            extractor.advance()
                        }
                    }
                }
                val o = codec.dequeueOutputBuffer(info, 10_000)
                if (o >= 0) {
                    if (info.size > 0) codec.getOutputImage(o)?.use(onFrame)
                    codec.releaseOutputBuffer(o, false)
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
                }
            }
        } finally {
            runCatching { codec?.stop() }
            codec?.release()
            extractor.release()
        }
    }

    /** Writes the normalised 160x160 crop of [image] into the model's input, channels first as PyTorch has them. */
    private fun fill(image: Image, box: DoubleArray?, rotation: Int) {
        val (yP, uP, vP) = image.planes
        val y = bulk(yP.buffer, 0)
        val u = bulk(uP.buffer, 1)
        val v = bulk(vP.buffer, 2)
        val ws = image.width
        val hs = image.height
        val quarter = rotation == 90 || rotation == 270
        val wu = if (quarter) hs else ws // the upright frame
        val hu = if (quarter) ws else hs
        // Sampled exactly as tools/swingnet_propose.py does, because the fine-tune was trained on those crops: OpenCV's
        // warpAffine, which is bilinear at the mapped point (no averaging), with SwingNet's grey outside the picture.
        // Area averaging instead moved events by several frames (checked with the Swift twin on 12 iPad clips).
        // With no box it is cv2.resize, which is bilinear at pixel centres.
        val stepX = (box?.get(2)?.times(wu) ?: wu.toDouble()) / SIZE
        val stepY = (box?.get(2)?.times(wu) ?: hu.toDouble()) / SIZE
        val left = box?.let { it[0] * wu } ?: (0.5 * stepX - 0.5)
        val top = box?.let { it[1] * wu } ?: (0.5 * stepY - 0.5)
        val plane = SIZE * SIZE
        /** Red, green and blue of an upright pixel packed into an Int; the padding grey outside the picture. */
        fun rgb(ux: Int, uy: Int): Int {
            if (ux < 0 || uy < 0 || ux >= wu || uy >= hu) return GREY
            val x: Int
            val yy: Int
            when (rotation) { // upright pixel back to the stored frame
                90 -> { x = uy; yy = hs - 1 - ux }
                180 -> { x = ws - 1 - ux; yy = hs - 1 - uy }
                270 -> { x = ws - 1 - uy; yy = ux }
                else -> { x = ux; yy = uy }
            }
            val luma = y[yy * yP.rowStride + x * yP.pixelStride].toInt() and 0xFF
            val cb = (u[(yy / 2) * uP.rowStride + (x / 2) * uP.pixelStride].toInt() and 0xFF) - 128
            val cr = (v[(yy / 2) * vP.rowStride + (x / 2) * vP.pixelStride].toInt() and 0xFF) - 128
            val r = (luma + (1436 * cr shr 10)).coerceIn(0, 255) // same conversion as PoseAnalyzer.toBitmap
            val g = (luma - (352 * cb + 731 * cr shr 10)).coerceIn(0, 255)
            val b = (luma + (1815 * cb shr 10)).coerceIn(0, 255)
            return (r shl 16) or (g shl 8) or b
        }
        for (oy in 0 until SIZE) {
            val sy = top + oy * stepY
            val y0 = floor(sy).toInt()
            val fy = sy - y0
            for (ox in 0 until SIZE) {
                val sx = left + ox * stepX
                val x0 = floor(sx).toInt()
                val fx = sx - x0
                val a = rgb(x0, y0)
                val b = rgb(x0 + 1, y0)
                val c = rgb(x0, y0 + 1)
                val d = rgb(x0 + 1, y0 + 1)
                for (ch in 0 until 3) {
                    val shift = 16 - 8 * ch
                    val value = ((a shr shift and 0xFF) * (1 - fx) + (b shr shift and 0xFF) * fx) * (1 - fy) +
                        ((c shr shift and 0xFF) * (1 - fx) + (d shr shift and 0xFF) * fx) * fy
                    floats.put(ch * plane + oy * SIZE + ox, (value.roundToInt() / 255f - MEAN[ch]) / STD[ch])
                }
            }
        }
    }

    private fun bulk(buffer: ByteBuffer, plane: Int): ByteArray {
        val size = buffer.remaining()
        val copy = planes[plane]?.takeIf { it.size == size } ?: ByteArray(size).also { planes[plane] = it }
        buffer.duplicate().get(copy)
        return copy
    }

    companion object {
        private const val SIZE = 160
        private const val GREY = (124 shl 16) or (116 shl 8) or 104 // SwingNet's mean colour, which is 0 after normalising
        private val MEAN = floatArrayOf(0.485f, 0.456f, 0.406f)
        private val STD = floatArrayOf(0.229f, 0.224f, 0.225f)
        private const val CNN = "swingnet_cnn.tflite"
        private const val SEQ = "swingnet_seq.bin"

        /** Null when this APK was built without the SwingNet files, which is the normal build. */
        fun create(context: Context): SwingNetRunner? {
            val assets = context.assets.list("") ?: return null
            if (CNN !in assets || SEQ !in assets) return null
            return try {
                val model = context.assets.open(CNN).use { it.readBytes() }
                val direct = ByteBuffer.allocateDirect(model.size).order(ByteOrder.nativeOrder()).put(model).apply { rewind() }
                // Two threads: leaves cores for the camera's encoder and live pose.
                val interpreter = Interpreter(direct, Interpreter.Options().setNumThreads(2))
                SwingNetRunner(interpreter, SwingNetEvents(ByteBuffer.wrap(context.assets.open(SEQ).use { it.readBytes() })))
            } catch (e: Throwable) {
                Log.e("SwingCapture", "SwingNet files are present but couldn't be loaded", e)
                null
            }
        }
    }
}
