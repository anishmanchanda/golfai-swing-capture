package golfai

class EncodedSample(val ptsUs: Long, val isKey: Boolean, val data: ByteArray)

/**
 * Keeps the last [windowUs] of encoded video in memory. Clips can only start on a keyframe,
 * so the oldest sample held is always a keyframe at or before the start of the window.
 */
class RollingBuffer(private val windowUs: Long) {
    private val samples = ArrayDeque<EncodedSample>()

    var bytes = 0L
        private set
    val size get() = samples.size
    val oldestUs get() = samples.firstOrNull()?.ptsUs

    fun add(sample: EncodedSample) {
        if (samples.isEmpty() && !sample.isKey) return // nothing is decodable until a keyframe
        samples.addLast(sample)
        bytes += sample.data.size
        evict(sample.ptsUs - windowUs)
    }

    /**
     * Samples from the last keyframe at or before [startUs]; the clip may start early, never late.
     * Null if that moment has already left the buffer, so a late clip can't pass unnoticed.
     */
    fun from(startUs: Long, endUs: Long = Long.MAX_VALUE): List<EncodedSample>? {
        val start = samples.indexOfLast { it.isKey && it.ptsUs <= startUs }
        if (start < 0) return null
        return samples.subList(start, samples.size).filter { it.ptsUs <= endUs }
    }

    val newestUs get() = samples.lastOrNull()?.ptsUs

    private fun evict(cutoffUs: Long) {
        while (true) {
            var nextKey = 1
            while (nextKey < samples.size && !samples[nextKey].isKey) nextKey++
            if (nextKey == samples.size || samples[nextKey].ptsUs > cutoffUs) return
            repeat(nextKey) { bytes -= samples.removeFirst().data.size }
        }
    }
}
