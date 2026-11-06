package golfai

import kotlin.math.abs

/** Share of brightness that changed between two small greyscale frames, from 0 to 1. Nearly free to run. */
class MotionGate {
    private var previous: ByteArray? = null

    fun update(luma: ByteArray): Double {
        val before = previous
        previous = luma
        if (before == null || before.size != luma.size || luma.isEmpty()) return 1.0
        var total = 0L
        for (i in luma.indices) total += abs((luma[i].toInt() and 0xFF) - (before[i].toInt() and 0xFF))
        return total / (luma.size * 255.0)
    }
}

/**
 * The battery-saving cascade: full-rate pose during movement or a swing, low-rate otherwise.
 * Pose must keep running while nothing moves, because the swing rule needs to see the still
 * address (see DESIGN.md D6). So there's no "off" state here.
 */
class PoseScheduler(private val s: Settings = Settings()) {
    private var lastRunMs = Long.MIN_VALUE / 2

    fun shouldRun(tMs: Long, motion: Double, swingActive: Boolean): Boolean {
        val due = swingActive || motion >= s.motionThreshold || tMs - lastRunMs >= s.idlePoseIntervalMs
        if (due) lastRunMs = tMs
        return due
    }
}
