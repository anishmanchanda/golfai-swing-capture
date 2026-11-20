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
    /** Shoulders above hips as a share of the torso: about 1 standing, near 0 bent over. */
    val upright get() = torso.let { if (it > 0) (hips.y - mid(leftShoulder, rightShoulder).y) / it else 0.0 }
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
    /** Kept because the top was high although the hands never rose again after impact. */
    val shortFinish: Boolean = false,
) {
    /** Bonus B3: time from address to top, divided by time from top to impact. */
    val tempo: Double? get() = (impactMs - topMs).takeIf { it > 0 }?.let { (topMs - addressMs).toDouble() / it }
}

enum class SwingPhase { IDLE, BACKSWING, DOWNSWING, FOLLOW }

/**
 * Finds swings one pose frame at a time from hand height above the hips, in torso lengths:
 * upright with hands low, a quick rise, a fast fall back down, then a rise again into the follow-through.
 * No stillness is needed before the swing, and the rise after impact is what separates a swing from a rehearsal.
 *
 * ponytail: rule-based, chosen on three reviewed videos. Train a small classifier on pose sequences if
 * hand-marked sessions show the rule has hit its limit.
 */
class SwingDetector(private val s: Settings = Settings()) {
    private enum class State { SEEK, BACKSWING, DOWNSWING, FOLLOW }
    private class Low(val frame: PoseFrame, val height: Double)

    private var state = State.SEEK
    private var last: PoseFrame? = null
    private var lastHeight = 0.0
    private val recent = ArrayDeque<PoseFrame>()
    private val torsos = ArrayDeque<Double>()
    private val lows = ArrayDeque<Low>()
    private var rising = false

    private var addressMs = 0L
    private var addressHeight = 0.0
    private var addressHipX = 0.0
    private var addressHipY = 0.0
    private var peakRise = 0.0
    private var topMs = 0L
    private var nearTopMs = 0L
    private var peakDownSpeed = 0.0
    private var impactMs = 0L
    private var reportedImpactMs = 0L
    private var followRisen = false
    private var followStillSince = -1L
    private var relaxedSince = -1L
    private var addressFrame: PoseFrame? = null
    private var topFrame: PoseFrame? = null
    private val armLevelUp = arrayOfNulls<Long>(2)   // left, right: wrist rises through shoulder height
    private val armLevelDown = arrayOfNulls<Long>(2) // left, right: wrist falls through shoulder height

    /** True from the first sign of a takeaway until the swing is finished or abandoned. Asks for full-rate pose. */
    val active get() = state != State.SEEK || rising

    /** Read-only, for the phase strip in the UI: where the rule is now. Never feeds a decision. */
    val phase: SwingPhase get() = when (state) {
        State.SEEK -> SwingPhase.IDLE
        State.BACKSWING -> SwingPhase.BACKSWING
        State.DOWNSWING -> SwingPhase.DOWNSWING
        State.FOLLOW -> SwingPhase.FOLLOW
    }

    /** Feed frames in time order. Returns a swing on the frame that completes one. */
    fun onFrame(f: PoseFrame): DetectedSwing? {
        val prev = last
        if (prev != null && f.tMs <= prev.tMs) return null
        if (f.torso <= 0.0) return null
        last = f
        val torso = smoothTorso(f.torso)
        val height = (f.hips.y - f.hands.y) / torso
        val prevHeight = lastHeight
        lastHeight = height
        if (prev == null) return null

        val gapMs = f.tMs - prev.tMs
        if (gapMs > s.maxGapMs) {
            val swing = if (state == State.FOLLOW && (followRisen || peakRise >= s.gapMinRise)) complete(prev.tMs, finishSeen = false) else null
            reset()
            return swing
        }

        val isStill = handSpeed(f, torso) < s.stillSpeed
        return when (state) {
            State.SEEK -> { seek(f, prev, height, torso); null }
            State.BACKSWING -> {
                noteArmLevel(prev, f, armLevelUp, rising = true)
                backswing(f, prev, height, prevHeight, torso, gapMs / 1000.0)
                null
            }
            State.DOWNSWING -> {
                noteArmLevel(prev, f, armLevelDown, rising = false)
                downswing(f, prev, height, prevHeight, torso, gapMs / 1000.0)
                null
            }
            State.FOLLOW -> follow(f, height, isStill)
        }
    }

    /** Call at the end of a session, so a swing still in its follow-through isn't lost. */
    fun flush(): DetectedSwing? {
        val end = last?.tMs ?: return null
        return if (state == State.FOLLOW && (followRisen || peakRise >= s.gapMinRise)) complete(end, finishSeen = false).also { reset() } else null
    }

    /** One bad torso reading on a fast-moving frame must not jump the hand height. */
    private fun smoothTorso(torso: Double): Double {
        torsos.addLast(torso)
        if (torsos.size > 9) torsos.removeFirst()
        return torsos.sorted()[torsos.size / 2]
    }

    /** Torso lengths per second over the last [Settings.speedWindowMs]; one frame is too noisy at 60 fps. */
    private fun handSpeed(f: PoseFrame, torso: Double): Double {
        recent.addLast(f)
        while (recent.size > 2 && f.tMs - recent[1].tMs >= s.speedWindowMs) recent.removeFirst()
        val from = recent.first()
        val seconds = (f.tMs - from.tMs) / 1000.0
        return if (seconds > 0) hypot(f.hands.x - from.hands.x, f.hands.y - from.hands.y) / torso / seconds else 0.0
    }

    private fun seek(f: PoseFrame, prev: PoseFrame, height: Double, torso: Double) {
        lows.addLast(Low(f, height))
        while (f.tMs - lows.first().frame.tMs > s.riseWindowMs) lows.removeFirst()
        val lowest = lows.minOf { it.height }
        rising = height - lowest >= s.wakeRise
        if (height - lowest < s.minRise) return
        val base = lows.last { it.height <= lowest + s.settleBand }
        if (base.height < s.minAddressHeight || base.frame.upright < s.minUpright) return

        addressFrame = base.frame
        addressMs = base.frame.tMs
        addressHeight = base.height
        addressHipX = base.frame.hips.x
        addressHipY = base.frame.hips.y
        peakRise = height - addressHeight
        topMs = f.tMs
        nearTopMs = f.tMs
        topFrame = f
        armLevelUp.fill(null)
        armLevelDown.fill(null)
        noteArmLevel(prev, f, armLevelUp, rising = true)
        if (hipShift(f, torso) > s.maxHipShift) reset() else state = State.BACKSWING
    }

    private fun backswing(f: PoseFrame, prev: PoseFrame, height: Double, prevHeight: Double, torso: Double, dt: Double) {
        val rise = height - addressHeight
        if (rise > peakRise) {
            peakRise = rise
            topMs = f.tMs
            topFrame = f
        }
        val nearTop = rise >= peakRise * s.topNearFraction || peakRise - rise < s.minTopFall
        if (nearTop) nearTopMs = f.tMs
        if (hipShift(f, torso) > s.maxHipShift || f.tMs - addressMs > s.maxBackswingMs) {
            reset()
            return
        }
        if (peakRise >= s.minRise && !nearTop) {
            if (topMs - addressMs < s.minBackswingMs && nearTopMs - addressMs < s.minBackswingMs) {
                reset()
                return
            }
            state = State.DOWNSWING
            peakDownSpeed = 0.0
            // At low pose rates this one frame can already be past impact, so it must count too.
            noteArmLevel(prev, f, armLevelDown, rising = false)
            downswing(f, prev, height, prevHeight, torso, dt)
        }
    }

    private fun downswing(f: PoseFrame, prev: PoseFrame, height: Double, prevHeight: Double, torso: Double, dt: Double) {
        peakDownSpeed = max(peakDownSpeed, (prevHeight - height) / dt)
        // Counted from the last frame near the top, so holding the club up there isn't a slow downswing.
        if (f.tMs - nearTopMs > s.maxDownswingMs || hipShift(f, torso) > s.maxHipShift) {
            reset()
            return
        }
        val impactHeight = addressHeight + s.impactBand
        val reachedBand = height <= impactHeight
        // At low pose rates impact can fall between two frames with the hands never seen near
        // address height: down on one frame, already rising on the next.
        val prevRise = prevHeight - addressHeight
        val reversed = height > prevHeight && prevRise < peakRise * s.reversalFraction
        if (!reachedBand && !reversed) return
        if (peakDownSpeed < s.minDownSpeed) {
            reset()
            return
        }
        impactMs = if (reachedBand) {
            // Impact usually falls between frames: interpolate the band crossing, then extrapolate
            // to address height at peak speed. The last frame's speed can't be used: the hands may
            // have reversed within it, and a near-zero speed would throw the estimate far off.
            val span = prevHeight - height
            val fraction = if (span > 0) ((prevHeight - impactHeight) / span).coerceIn(0.0, 1.0) else 1.0
            (prev.tMs + (f.tMs - prev.tMs) * fraction + s.impactBand / peakDownSpeed * 1000).toLong()
        } else {
            minOf(prev.tMs + (prevRise.coerceAtLeast(0.0) / peakDownSpeed * 1000).toLong(), f.tMs)
        }
        // Wider frame gaps land later (the hands slow before impact, so the straight line between frames crosses
        // late). Only the reported time moves; the follow-through timing below keeps impactMs, so detection is unchanged.
        val lag = if (reachedBand) s.bandImpactLag else s.reversalImpactLag
        reportedImpactMs = impactMs - (lag * (f.tMs - prev.tMs - s.fullRateGapMs).coerceAtLeast(0)).toLong()
        followRisen = false
        followStillSince = -1
        relaxedSince = -1
        state = State.FOLLOW
    }

    private fun follow(f: PoseFrame, height: Double, isStill: Boolean): DetectedSwing? {
        val rise = height - addressHeight
        if (!followRisen) {
            if (rise >= s.minFollowRise) followRisen = true
            else if (f.tMs - impactMs > s.followWaitMs) {
                // A full backswing with a short finish is a swing (GolfAI); a waggle or a bend never gets this high.
                val swing = if (peakRise >= s.shortFinishTopRise) complete(f.tMs, finishSeen = false, shortFinish = true) else null
                reset()
                return swing
            }
            return null
        }
        // Back down means it's over, and keeps a second swing straight after out of this clip.
        if (rise <= s.relaxedRise) {
            if (relaxedSince < 0) relaxedSince = f.tMs
            if (f.tMs - relaxedSince >= s.relaxedHoldMs) return complete(relaxedSince, finishSeen = true).also { reset() }
        } else {
            relaxedSince = -1
        }
        // The brief's finish is "just before the golfer relaxes the final pose", not when the hands first stop.
        if (isStill) {
            if (followStillSince < 0) followStillSince = f.tMs
            if (f.tMs - followStillSince >= s.maxFinishHoldMs) return complete(f.tMs, finishSeen = true).also { reset() }
            return null
        }
        if (followStillSince >= 0 && f.tMs - followStillSince >= s.finishStillMs) {
            return complete(f.tMs, finishSeen = true).also { reset() }
        }
        followStillSince = -1
        if (f.tMs - impactMs > s.maxFollowMs) return complete(f.tMs, finishSeen = false).also { reset() }
        return null
    }

    private fun complete(finishMs: Long, finishSeen: Boolean, shortFinish: Boolean = false): DetectedSwing {
        val riseScore = (peakRise / 1.5).coerceAtMost(1.0)
        val speedScore = (peakDownSpeed / (2 * s.minDownSpeed)).coerceAtMost(1.0)
        // About half the short-finish swings on the held-out videos were real (short_finish_signal.md).
        val pathScore = if (shortFinish) 0.5 else if (finishSeen) 1.0 else 0.7
        val confidence = pathScore * (0.5 + 0.25 * riseScore + 0.25 * speedScore)
        val look = classifyView(addressFrame, topFrame, s)
        val lead = when (look.handedness) { "right" -> 0; "left" -> 1; else -> null } // the lead arm is the left for a right-hander
        return DetectedSwing(
            addressMs, topMs, reportedImpactMs, finishMs,
            clipStartMs = max(0, addressMs - s.prePadMs),
            clipEndMs = finishMs + s.postPadMs,
            confidence = confidence,
            midBackswingMs = lead?.let { armLevelUp[it] },
            midDownswingMs = lead?.let { armLevelDown[it] },
            view = look.view,
            handedness = look.handedness,
            shortFinish = shortFinish,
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

    private fun reset() {
        state = State.SEEK
        lows.clear()
        rising = false
    }
}
