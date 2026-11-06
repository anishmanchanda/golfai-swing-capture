package golfai.capture

import android.media.MediaCodec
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
        decoder.configure(format, analysis, null, 0)
        decoder.setVideoScalingMode(MediaCodec.VIDEO_SCALING_MODE_SCALE_TO_FIT)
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
                    decoder.releaseOutputBuffer(out, info.size > 0) // render to the analysis stream
                    outputDone = info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0
                }
            }
        } finally {
            runCatching { decoder.stop() }
            decoder.release()
            extractor.release()
        }
    }

    private fun waitUntil(realtimeNs: Long) {
        while (!stopped) {
            val waitMs = (realtimeNs - SystemClock.elapsedRealtimeNanos()) / 1_000_000
            if (waitMs <= 0) return
            Thread.sleep(waitMs.coerceAtMost(100))
        }
    }
}
