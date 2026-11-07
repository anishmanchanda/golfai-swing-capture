package golfai.capture

import android.graphics.ImageFormat
import android.media.Image
import android.media.ImageWriter
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.SystemClock
import android.view.Surface
import java.nio.ByteBuffer

/**
 * The brief's test: plays a video file "at normal speed, as if it came from the camera".
 * Frames are released on the wall clock and go through the same rolling buffer and the same
 * analysis stream as the camera, so a slow pipeline drops frames here too.
 */
class FileSource(
    private val path: String,
    private val session: CaptureSession,
    private val analysis: Surface,
    private val onFinished: (error: String?) -> Unit,
) {
    @Volatile private var stopped = false
    private var thread: Thread? = null

    fun start() {
        thread = Thread({
            val error = runCatching { play() }.exceptionOrNull()
            onFinished(error?.let { it.message ?: it.toString() })
        }, "file-source").apply { start() }
    }

    fun stop() {
        stopped = true
    }

    private fun play() {
        val extractor = MediaExtractor().apply { setDataSource(path) }
        val track = (0 until extractor.trackCount).firstOrNull {
            extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("video/") == true
        } ?: error("No video track in $path")
        extractor.selectTrack(track)
        val format = extractor.getTrackFormat(track)
        session.onFormat(format)

        val decoder = MediaCodec.createDecoderByType(format.getString(MediaFormat.KEY_MIME)!!)
        // Local fix for vivo V2040 (Snapdragon SM7150, Android 13): when the decoder renders straight
        // into the analysis ImageReader, its buffers can't be read by the CPU (planes come back null and
        // the app aborts). So decode to CPU-readable images, scale each one to the analysis size, and
        // queue it into the same ImageReader with an ImageWriter. Wall-clock pacing and frame dropping
        // are unchanged.
        val decodeFormat = MediaFormat().apply {
            for (key in format.keys) when (format.getValueTypeForKey(key)) {
                MediaFormat.TYPE_INTEGER -> setInteger(key, format.getInteger(key))
                MediaFormat.TYPE_LONG -> setLong(key, format.getLong(key))
                MediaFormat.TYPE_FLOAT -> setFloat(key, format.getFloat(key))
                MediaFormat.TYPE_STRING -> setString(key, format.getString(key))
                MediaFormat.TYPE_BYTE_BUFFER -> setByteBuffer(key, format.getByteBuffer(key))
            }
            setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible)
        }
        decoder.configure(decodeFormat, null, null, 0)
        val writer = ImageWriter.newInstance(analysis, 2, ImageFormat.YUV_420_888)
        decoder.start()

        val info = MediaCodec.BufferInfo()
        val sample = ByteBuffer.allocate(8 * 1024 * 1024)
        val startedAt = SystemClock.elapsedRealtimeNanos()
        var firstPts = -1L
        var inputDone = false
        var outputDone = false
        try {
            while (!outputDone && !stopped) {
                if (!inputDone) {
                    val index = decoder.dequeueInputBuffer(5_000)
                    if (index >= 0) {
                        sample.clear()
                        val size = extractor.readSampleData(sample, 0)
                        if (size < 0) {
                            decoder.queueInputBuffer(index, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                            inputDone = true
                        } else {
                            val pts = extractor.sampleTime
                            if (firstPts < 0) firstPts = pts
                            waitUntil(startedAt + (pts - firstPts) * 1000)
                            val data = ByteArray(size)
                            sample.position(0)
                            sample.get(data)
                            session.onSample(pts, extractor.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC != 0, data)
                            decoder.getInputBuffer(index)!!.apply {
                                clear()
                                put(data)
                            }
                            decoder.queueInputBuffer(index, 0, size, pts, 0)
                            extractor.advance()
                        }
                    }
                }
                val out = decoder.dequeueOutputBuffer(info, 5_000)
                if (out >= 0) {
                    if (info.size > 0 && !stopped) {
                        decoder.getOutputImage(out)?.use { forward(writer, it, info.presentationTimeUs * 1000) }
                    }
                    decoder.releaseOutputBuffer(out, false)
                    outputDone = info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0
                }
            }
        } finally {
            runCatching { decoder.stop() }
            decoder.release()
            writer.close()
            extractor.release()
        }
    }

    /** Scales a decoded frame to the analysis size (nearest pixel) and sends it to the analysis stream. */
    private fun forward(writer: ImageWriter, src: Image, timestampNs: Long) {
        val dst = writer.dequeueInputImage()
        val crop = src.cropRect
        copyPlane(src.planes[0], crop.left, crop.top, crop.width(), crop.height(), dst.planes[0], dst.width, dst.height, 0)
        for (p in 1..2) {
            copyPlane(src.planes[p], crop.left / 2, crop.top / 2, crop.width() / 2, crop.height() / 2,
                dst.planes[p], dst.width / 2, dst.height / 2, p)
        }
        dst.timestamp = timestampNs
        writer.queueInputImage(dst)
    }

    private val srcCopies = arrayOfNulls<ByteArray>(3)
    private val dstCopies = arrayOfNulls<ByteArray>(3)

    private fun copyPlane(
        sp: Image.Plane, sx0: Int, sy0: Int, sw: Int, sh: Int,
        dp: Image.Plane, dw: Int, dh: Int, index: Int,
    ) {
        // Bulk copies: reading a ByteBuffer one value at a time is far too slow.
        val srcBuf = sp.buffer.duplicate()
        val s = srcCopies[index]?.takeIf { it.size == srcBuf.remaining() }
            ?: ByteArray(srcBuf.remaining()).also { srcCopies[index] = it }
        srcBuf.get(s)
        // Read the destination first: in NV12 the U and V planes share memory, so only touch our own bytes.
        val dstBuf = dp.buffer.duplicate()
        val start = dstBuf.position()
        val d = dstCopies[index]?.takeIf { it.size == dstBuf.remaining() }
            ?: ByteArray(dstBuf.remaining()).also { dstCopies[index] = it }
        dstBuf.get(d)
        val sRow = sp.rowStride
        val sPix = sp.pixelStride
        val dRow = dp.rowStride
        val dPix = dp.pixelStride
        val xs = IntArray(dw) { (sx0 + (it * sw + sw / 2) / dw) * sPix }
        for (y in 0 until dh) {
            val srcRow = (sy0 + (y * sh + sh / 2) / dh) * sRow
            var o = y * dRow
            for (x in 0 until dw) {
                d[o] = s[srcRow + xs[x]]
                o += dPix
            }
        }
        dstBuf.position(start)
        dstBuf.put(d)
    }

    private fun waitUntil(realtimeNs: Long) {
        while (!stopped) {
            val waitMs = (realtimeNs - SystemClock.elapsedRealtimeNanos()) / 1_000_000
            if (waitMs <= 0) return
            Thread.sleep(waitMs.coerceAtMost(100))
        }
    }
}
