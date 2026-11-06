package golfai

import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.max

data class Pt(val x: Double, val y: Double)

/** One frame of body points in pixels, with y pointing down. */
data class PoseFrame(
    val tMs: Long,
    val leftWrist: Pt,
    val rightWrist: Pt,
    val leftShoulder: Pt,
    val rightShoulder: Pt,
    val leftHip: Pt,
    val rightHip: Pt,
) {
    val hands get() = mid(leftWrist, rightWrist)
    val hips get() = mid(leftHip, rightHip)
    val torso get() = mid(leftShoulder, rightShoulder).let { hypot(it.x - hips.x, it.y - hips.y) }
    private fun mid(a: Pt, b: Pt) = Pt((a.x + b.x) / 2, (a.y + b.y) / 2)
}

/** [confidence] is a heuristic, not a calibrated probability. */
data class DetectedSwing(
    val addressMs: Long,
    val topMs: Long,
    val impactMs: Long,
    val finishMs: Long,
    val clipStartMs: Long,
    val clipEndMs: Long,
    val confidence: Double,
    val midBackswingMs: Long? = null,
    val midDownswingMs: Long? = null,
    val view: String? = null,
    val handedness: String? = null,
) {
    /** Bonus B3: time from address to top, divided by time from top to impact. */
    val tempo: Double? get() = (impactMs - topMs).takeIf { it > 0 }?.let { (topMs - addressMs).toDouble() / it }
}

/**
 * Finds swings one pose frame at a time: rest, hands rise relative to address,
 * come back down fast to near address height, then settle.
 *
 * ponytail: rule-based and tuned on synthetic swings only. Train a small classifier on pose
 * sequences if labelled sessions show too many false or missed clips.
 */
class SwingDetector(private val s: Settings = Settings()) {
    private enum class State { IDLE, BACKSWING, DOWNSWING, FOLLOW }

    private var state = State.IDLE
    private var last: PoseFrame? = null
    private val recent = ArrayDeque<PoseFrame>()
    private var stillSince = -1L

    private var addressMs = 0L
    private var addressY = 0.0
    private var addressHipX = 0.0
    private var addressHipY = 0.0
    private var peakRise = 0.0
    private var topMs = 0L
    private var peakDownSpeed = 0.0
    private var impactMs = 0L
    private var followStillSince = -1L
    private var addressFrame: PoseFrame? = null
    private var topFrame: PoseFrame? = null
    private val armLevelUp = arrayOfNulls<Long>(2)   // left, right: wrist rises through shoulder height
    private val armLevelDown = arrayOfNulls<Long>(2) // left, right: wrist falls through shoulder height

    /** True from the takeaway until the swing is finished or abandoned. */
    val active get() = state != State.IDLE

    /** Feed frames in time order. Returns a swing on the frame that completes one. */
    fun onFrame(f: PoseFrame): DetectedSwing? {
        val prev = last
        last = f
        val torso = f.torso
        if (prev == null || f.tMs <= prev.tMs || torso <= 0.0) return null

        val gapMs = f.tMs - prev.tMs
        if (gapMs > s.maxGapMs) {
            if (state == State.FOLLOW) return complete(prev.tMs, finishSeen = false).also { reset() }
            reset()
            return null
        }

        val dt = gapMs / 1000.0
        val isStill = handSpeed(f, torso) < s.stillSpeed

        return when (state) {
            State.IDLE -> idle(f, prev, isStill)
            State.BACKSWING -> {
                noteArmLevel(prev, f, armLevelUp, rising = true)
                backswing(f, prev, isStill, torso, dt)
            }
            State.DOWNSWING -> {
                noteArmLevel(prev, f, armLevelDown, rising = false)
                downswing(f, prev, torso, dt)
            }
            State.FOLLOW -> follow(f, isStill)
        }
    }

    /** Call at the end of a session, so a swing still in its follow-through isn't lost. */
    fun flush(): DetectedSwing? {
        val end = last?.tMs ?: return null
        return if (state == State.FOLLOW) complete(end, finishSeen = false).also { reset() } else null
    }

    /** Torso lengths per second over the last [Settings.speedWindowMs]; one frame is too noisy at 60 fps. */
    private fun handSpeed(f: PoseFrame, torso: Double): Double {
        recent.addLast(f)
        while (recent.size > 2 && f.tMs - recent[1].tMs >= s.speedWindowMs) recent.removeFirst()
        val from = recent.first()
        val seconds = (f.tMs - from.tMs) / 1000.0
        return if (seconds > 0) hypot(f.hands.x - from.hands.x, f.hands.y - from.hands.y) / torso / seconds else 0.0
    }

    private fun idle(f: PoseFrame, prev: PoseFrame, isStill: Boolean): DetectedSwing? {
        if (isStill) {
            if (stillSince < 0) stillSince = prev.tMs
            return null
        }
        if (stillSince >= 0 && prev.tMs - stillSince >= s.addressStillMs) {
            state = State.BACKSWING
            addressMs = prev.tMs
            addressY = prev.hands.y
            addressHipX = prev.hips.x
            addressHipY = prev.hips.y
            peakRise = 0.0
            topMs = f.tMs
            addressFrame = prev
            topFrame = f
            armLevelUp.fill(null)
            armLevelDown.fill(null)
        }
        stillSince = -1
        return null
    }

    private fun backswing(f: PoseFrame, prev: PoseFrame, isStill: Boolean, torso: Double, dt: Double): DetectedSwing? {
        val rise = (addressY - f.hands.y) / torso
        if (rise > peakRise) {
            peakRise = rise
            topMs = f.tMs
            topFrame = f
        }
        val walked = hipShift(f, torso) > s.maxHipShift
        val tooSlow = f.tMs - addressMs > s.maxBackswingMs
        val settledLow = isStill && peakRise < s.minRise
        val fellBackLow = peakRise < s.minRise && rise <= 0.0 && f.tMs - addressMs > s.minBackswingMs
        if (walked || tooSlow || settledLow || fellBackLow) {
            restartFromStill(f, isStill)
            return null
        }
        val startedDown = peakRise >= s.minRise && rise <= peakRise * (1 - s.topDropFraction)
        if (startedDown) {
            if (topMs - addressMs < s.minBackswingMs) {
                restartFromStill(f, isStill)
                return null
            }
            state = State.DOWNSWING
            peakDownSpeed = 0.0
            // At low pose rates this one frame can already be past impact, so it must count too.
            noteArmLevel(prev, f, armLevelDown, rising = false)
            return downswing(f, prev, torso, dt)
        }
        return null
    }

    private fun downswing(f: PoseFrame, prev: PoseFrame, torso: Double, dt: Double): DetectedSwing? {
        peakDownSpeed = max(peakDownSpeed, (f.hands.y - prev.hands.y) / torso / dt)
        if (f.tMs - topMs > s.maxDownswingMs || hipShift(f, torso) > s.maxHipShift) {
            reset()
            return null
        }
        val impactY = addressY - s.impactBand * torso
        if (f.hands.y >= impactY) {
            if (peakDownSpeed < s.minDownSpeed) {
                reset()
                return null
            }
            // Impact usually falls between frames: interpolate the band crossing, then extrapolate
            // to address height at peak speed. The last frame's speed can't be used: the hands may
            // have reversed within it, and a near-zero speed would throw the estimate far off.
            val span = f.hands.y - prev.hands.y
            val fraction = if (span > 0) ((impactY - prev.hands.y) / span).coerceIn(0.0, 1.0) else 1.0
            val crossingMs = prev.tMs + (f.tMs - prev.tMs) * fraction
            impactMs = (crossingMs + s.impactBand / peakDownSpeed * 1000).toLong()
            followStillSince = -1
            state = State.FOLLOW
            return null
        }
        // At low pose rates impact can fall between two frames with the hands never seen near
        // address height: down on one frame, already rising on the next. The hands reversed
        // between them, so estimate impact from the last downward frame at peak speed.
        val risingAgain = f.hands.y < prev.hands.y
        val prevRise = (addressY - prev.hands.y) / torso
        if (risingAgain && prevRise < peakRise * s.reversalFraction && peakDownSpeed >= s.minDownSpeed) {
            val toAddressMs = prevRise.coerceAtLeast(0.0) / peakDownSpeed * 1000
            impactMs = minOf(prev.tMs + toAddressMs.toLong(), f.tMs)
            followStillSince = -1
            state = State.FOLLOW
        }
        return null
    }

    private fun follow(f: PoseFrame, isStill: Boolean): DetectedSwing? {
        // The brief's finish is "just before the golfer relaxes the final pose", not when the hands first stop.
        if (isStill) {
            if (followStillSince < 0) followStillSince = f.tMs
            if (f.tMs - followStillSince >= s.maxFinishHoldMs) {
                return complete(f.tMs, finishSeen = true).also { reset() }
            }
            return null
        }
        if (followStillSince >= 0 && f.tMs - followStillSince >= s.finishStillMs) {
            return complete(f.tMs, finishSeen = true).also { reset() }
        }
        followStillSince = -1
        if (f.tMs - impactMs > s.maxFollowMs) {
            return complete(f.tMs, finishSeen = false).also { reset() }
        }
        return null
    }

    private fun complete(finishMs: Long, finishSeen: Boolean): DetectedSwing {
        val riseScore = (peakRise / 1.5).coerceAtMost(1.0)
        val speedScore = (peakDownSpeed / (2 * s.minDownSpeed)).coerceAtMost(1.0)
        val confidence = (if (finishSeen) 1.0 else 0.7) * (0.5 + 0.25 * riseScore + 0.25 * speedScore)
        val look = classifyView(addressFrame, topFrame, s)
        val lead = when (look.handedness) { "right" -> 0; "left" -> 1; else -> null } // the lead arm is the left for a right-hander
        return DetectedSwing(
            addressMs, topMs, impactMs, finishMs,
            clipStartMs = max(0, addressMs - s.prePadMs),
            clipEndMs = finishMs + s.postPadMs,
            confidence = confidence,
            midBackswingMs = lead?.let { armLevelUp[it] },
            midDownswingMs = lead?.let { armLevelDown[it] },
            view = look.view,
            handedness = look.handedness,
        )
    }

    /** Lead arm level with the ground is approximated by the wrist crossing shoulder height. */
    private fun noteArmLevel(prev: PoseFrame, f: PoseFrame, into: Array<Long?>, rising: Boolean) {
        fun check(side: Int, prevWrist: Pt, prevShoulder: Pt, wrist: Pt, shoulder: Pt) {
            if (into[side] != null) return
            val before = prevWrist.y - prevShoulder.y // positive means the wrist is below the shoulder
            val after = wrist.y - shoulder.y
            val crossed = if (rising) before > 0 && after <= 0 else before < 0 && after >= 0
            if (crossed) into[side] = prev.tMs + ((f.tMs - prev.tMs) * before / (before - after)).toLong()
        }
        check(0, prev.leftWrist, prev.leftShoulder, f.leftWrist, f.leftShoulder)
        check(1, prev.rightWrist, prev.rightShoulder, f.rightWrist, f.rightShoulder)
    }

    private fun hipShift(f: PoseFrame, torso: Double) =
        max(abs(f.hips.x - addressHipX), abs(f.hips.y - addressHipY)) / torso

    private fun restartFromStill(f: PoseFrame, isStill: Boolean) {
        reset()
        if (isStill) stillSince = f.tMs
    }

    private fun reset() {
        state = State.IDLE
        stillSince = -1
    }
}
