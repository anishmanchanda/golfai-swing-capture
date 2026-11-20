package golfai.capture

import android.media.MediaCodec
import android.media.MediaFormat
import android.media.MediaMuxer
import android.os.Build
import android.util.Log
import golfai.DetectedSwing
import golfai.DeviceReport
import golfai.EncodedSample
import golfai.Outbox
import golfai.RollingBuffer
import golfai.SessionResult
import golfai.Settings
import golfai.SwingResult
import java.io.File
import java.nio.ByteBuffer
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import kotlin.math.abs

/**
 * One recording: holds the rolling buffer, cuts clips when a swing is detected, and keeps the
 * result file current. The source (camera or file) only has to deliver encoded samples.
 */
class CaptureSession(
    val id: String,
    private val dir: File,
    private val outbox: Outbox,
    private val videoName: String,
    private val batteryUsedPct: () -> Double?,
    private val rotation: Int = 0, // written into each clip so it plays upright
    private val settings: Settings = Settings(),
    private val net: SwingNetRunner? = null, // experimental; null in a normal build
    private val onSaved: ((SwingResult, File) -> Unit)? = null, // UI only: the swing-saved card; called on the writer thread
) {
    private val lock = Any()
    // SwingNet runs on its own thread so a slow clip never holds up saving the next one.
    private val netWorker = Executors.newSingleThreadExecutor()
    // Recent pose (time, hips x, hips y, torso length; in units of the upright frame's width) for SwingNet's crop.
    private val poses = ArrayDeque<DoubleArray>()
    private val buffer = RollingBuffer(settings.bufferMs * 1000)
    private val clipsDir = File(dir, "clips").apply { mkdirs() }
    private val writer = Executors.newSingleThreadExecutor()
    private val waiting = ArrayList<Pair<DetectedSwing, Boolean>>()
    private val results = ArrayList<SwingResult>()
    // Every frame's time, so swings.json can give real frame numbers at a variable frame rate. ~1 MB for 30 min at 60 fps.
    private val frameMs = ArrayList<Long>()

    private var format: MediaFormat? = null
    private var firstPtsUs: Long? = null
    private var newestPtsUs = 0L
    private var imageOffsetUs: Long? = null
    private var swingCount = 0
    private var testClips = 0

    var samplesSeen = 0L
        private set
    var totalBytes = 0L
        private set
    var lostClips = 0
        private set
    @Volatile var poseRuns = 0L
    val clipCount: Int get() = synchronized(lock) { results.count { it.clip != null } }
    val bufferBytes: Long get() = synchronized(lock) { buffer.bytes }
    val durationMs: Long get() = synchronized(lock) { firstPtsUs?.let { (newestPtsUs - it) / 1000 } ?: 0 }

    /** A copy of every swing so far, for the end-of-session card. */
    fun swings(): List<SwingResult> = synchronized(lock) { results.toList() }

    fun onFormat(newFormat: MediaFormat) = synchronized(lock) { format = newFormat }

    /** Called for every encoded frame, on the source's thread. Never does slow work here. */
    fun onSample(ptsUs: Long, isKey: Boolean, data: ByteArray) {
        val due = synchronized(lock) {
            if (firstPtsUs == null) firstPtsUs = ptsUs
            buffer.add(EncodedSample(ptsUs, isKey, data))
            frameMs.add((ptsUs - firstPtsUs!!) / 1000)
            newestPtsUs = maxOf(newestPtsUs, ptsUs)
            samplesSeen++
            totalBytes += data.size
            val newestMs = (newestPtsUs - firstPtsUs!!) / 1000
            val ready = waiting.filter { it.first.clipEndMs <= newestMs }
            waiting.removeAll(ready)
            ready
        }
        due.forEach { (swing, test) -> writer.execute { writeClip(swing, test) } }
    }

    /**
     * Milliseconds from the start of the video for an analysis frame, or null before video exists.
     * Analysis frames and encoded samples should share a clock (DESIGN.md D18). If a phone shows
     * they don't, the gap seen on the first frame is removed.
     */
    fun timeMs(imageTimestampNs: Long): Long? = synchronized(lock) {
        val first = firstPtsUs ?: return null
        val imageUs = imageTimestampNs / 1000
        val offset = imageOffsetUs ?: run {
            val gap = imageUs - newestPtsUs
            (if (abs(gap) > 2_000_000) gap else 0L).also { imageOffsetUs = it }
        }
        (imageUs - offset - first) / 1000
    }

    fun onSwing(swing: DetectedSwing) = synchronized(lock) { waiting.add(swing to false); Unit }

    fun onPose(tMs: Long, hipsX: Double, hipsY: Double, torso: Double) {
        if (net == null) return
        synchronized(lock) {
            poses.addLast(doubleArrayOf(tMs.toDouble(), hipsX, hipsY, torso))
            while (poses.first()[0] < tMs - 60_000) poses.removeFirst()
        }
    }

    /** The square tools/swingnet_propose.py cuts: 5.5 torsos wide around the median hips during the clip. */
    private fun golferBox(startMs: Long, endMs: Long): DoubleArray? {
        val window = synchronized(lock) { poses.filter { it[0] >= startMs && it[0] <= endMs && it[3] > 0 } }
        if (window.isEmpty()) return null
        fun median(i: Int) = window.map { it[i] }.sorted().let { (it[(it.size - 1) / 2] + it[it.size / 2]) / 2 }
        val side = 5.5 * median(3)
        return doubleArrayOf(median(1) - side / 2, median(2) - 0.6 * side, side)
    }

    private fun runNet(runner: SwingNetRunner, swingId: Int, file: File, timesMs: List<Long>, box: DoubleArray?) {
        val found = runner.run(file, timesMs, box, rotation)
        Log.i("SwingCapture", "SwingNet ${file.name}: ${found.frames} frames, decode ${found.decodeMs} ms, cnn ${found.cnnMs} ms, seq ${found.seqMs} ms ${found.error ?: ""}")
        synchronized(lock) {
            val i = results.indexOfFirst { it.swingId == swingId }
            if (i >= 0) results[i] = results[i].copy(net = found)
        }
        runCatching { writer.execute { writeResult() } } // the writer may already be closed; close() writes the final result
    }

    /** The buffer test: saves the last 3 seconds on demand. Kept out of the results. */
    fun saveTestClip() = synchronized(lock) {
        val now = durationMs
        val start = (now - 3000).coerceAtLeast(0)
        waiting.add(DetectedSwing(start, start, start, now, start, now, 0.0) to true)
        Unit
    }

    /** Finishes anything waiting and writes the final result. Blocks until done. */
    fun close() {
        val remaining = synchronized(lock) { waiting.toList().also { waiting.clear() } }
        remaining.forEach { (swing, test) -> writer.execute { writeClip(swing, test) } }
        writer.shutdown()
        writer.awaitTermination(60, TimeUnit.SECONDS)
        netWorker.shutdown() // every clip has been handed over by now; wait for SwingNet's backlog
        if (!netWorker.awaitTermination(15, TimeUnit.MINUTES)) Log.w("SwingCapture", "SwingNet was still running at close")
        writeResult()
    }

    /** Refreshes the numbers in the result file during a long session. */
    fun refreshResult() {
        if (!writer.isShutdown) writer.execute { writeResult() }
    }

    private fun writeClip(swing: DetectedSwing, test: Boolean) {
        val (samples, videoFormat, first) = synchronized(lock) {
            val base = firstPtsUs ?: return
            Triple(buffer.from(base + swing.clipStartMs * 1000, base + swing.clipEndMs * 1000), format, base)
        }
        if (samples.isNullOrEmpty() || videoFormat == null) {
            // The start has already left the buffer. Say so rather than save a late clip.
            synchronized(lock) {
                if (!test) {
                    lostClips++
                    results.add(SwingResult(++swingCount, swing))
                }
            }
            writeResult()
            return
        }
        val name = if (test) "test_%03d.mp4".format(++testClips) else "swing_%03d.mp4".format(synchronized(lock) { swingCount + 1 })
        val file = File(clipsDir, name)
        try {
            writeMp4(file, videoFormat, samples)
        } catch (e: Exception) {
            // One bad clip must not end a 30-minute session. Record the swing and carry on.
            Log.e("SwingCapture", "Couldn't write $name", e)
            file.delete()
            synchronized(lock) {
                if (!test) {
                    lostClips++
                    results.add(SwingResult(++swingCount, swing))
                }
            }
            writeResult()
            return
        }
        if (test) return

        // Report where the file really starts and ends, since it starts on a keyframe (DESIGN.md D5).
        val actual = swing.copy(
            clipStartMs = (samples.minOf { it.ptsUs } - first) / 1000,
            clipEndMs = (samples.maxOf { it.ptsUs } - first) / 1000,
        )
        val swingId = synchronized(lock) { results.add(SwingResult(++swingCount, actual, clip = "clips/$name")); swingCount }
        outbox.enqueue(file, "${id}__$name")
        writeResult()
        onSaved?.invoke(synchronized(lock) { results.last { it.swingId == swingId } }, file)
        net?.let { runner ->
            val times = samples.map { (it.ptsUs - first) / 1000 }.sorted()
            val box = golferBox(actual.clipStartMs, actual.clipEndMs)
            netWorker.execute { runNet(runner, swingId, file, times, box) }
        }
    }

    private fun writeMp4(file: File, videoFormat: MediaFormat, samples: List<EncodedSample>) {
        val muxer = MediaMuxer(file.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
        try {
            muxer.setOrientationHint(rotation)
            val track = muxer.addTrack(videoFormat)
            muxer.start()
            val info = MediaCodec.BufferInfo()
            for (sample in samples) {
                info.set(0, sample.data.size, sample.ptsUs, if (sample.isKey) MediaCodec.BUFFER_FLAG_KEY_FRAME else 0)
                muxer.writeSampleData(track, ByteBuffer.wrap(sample.data), info)
            }
            muxer.stop()
        } finally {
            muxer.release()
        }
    }

    private fun writeResult() {
        val (swings, duration, processed) = synchronized(lock) {
            val ms = firstPtsUs?.let { (newestPtsUs - it) / 1000 } ?: 0
            Triple(results.toList(), ms, if (ms > 0) poseRuns * 1000.0 / ms else null)
        }
        val frames = synchronized(lock) { frameMs.toLongArray() }.apply { sort() }
        val fps = if (duration > 0) samplesSeen * 1000.0 / duration else null
        val result = SessionResult(
            video = videoName,
            fps = fps,
            durationMs = duration,
            device = DeviceReport(
                model = "${Build.MANUFACTURER} ${Build.MODEL}",
                fpsProcessed = processed,
                batteryUsedPct = batteryUsedPct(),
                uploadedMb = outbox.sentBytes("${id}__") / 1e6,
                fullVideoMb = totalBytes / 1e6,
            ),
            swings = swings,
        )
        write("result.json", result.toJson())
        write("swings.json", result.toSwingsJson { t -> nearestFrame(frames, t) })
    }

    private fun write(name: String, text: String) {
        val temp = File(dir, "$name.tmp")
        temp.writeText(text)
        val target = File(dir, name)
        temp.renameTo(target)
        outbox.enqueue(target, "${id}__$name")
    }

    /** Zero-based index of the frame nearest [t] in sorted frame times, or null before any frame. */
    private fun nearestFrame(frames: LongArray, t: Long): Long? {
        if (frames.isEmpty()) return null
        val i = frames.binarySearch(t).let { if (it >= 0) it else -it - 1 }
        return when {
            i == 0 -> 0L
            i == frames.size -> frames.size - 1L
            t - frames[i - 1] <= frames[i] - t -> i - 1L
            else -> i.toLong()
        }
    }
}
