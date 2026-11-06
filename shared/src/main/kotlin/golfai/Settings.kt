package golfai

/**
 * Every tunable in one place, so a curveball is a settings change.
 * Lengths marked "torso" are torso lengths, which makes the rule independent of camera distance.
 * These values are starting guesses tuned only on synthetic swings. Tune them on labelled sessions.
 */
data class Settings(
    val addressStillMs: Long = 250,      // hands must rest this long before a swing can start
    val stillSpeed: Double = 0.4,        // torso/s; below this the hands count as still
    val minRise: Double = 0.5,           // torso; hands must rise this far above address (wedges pass)
    val topDropFraction: Double = 0.15,  // fall from peak that confirms the downswing has begun
    val impactBand: Double = 0.2,        // torso above address; hands often stop short of address height
    val reversalFraction: Double = 0.6,  // hands reversing below this share of peak height counts as impact
    val minBackswingMs: Long = 250,      // faster than this is a tracking glitch
    val maxBackswingMs: Long = 2500,
    val maxDownswingMs: Long = 700,
    val minDownSpeed: Double = 2.5,      // torso/s; lowering the hands slowly is not a swing
    val maxHipShift: Double = 0.8,       // torso; moving further than this is walking, not swinging
    val maxGapMs: Long = 500,            // longer pose loss abandons a swing before impact
    // Measure speed over this span. Real pose jitter is about 4-8 px a frame (ref 10), so 100 ms read a
    // resting golfer as moving, and more frames found fewer swings (40 at 25 fps, 47 at 15 fps; now 49 and 46).
    val speedWindowMs: Long = 200,
    val finishStillMs: Long = 300,       // hands must hold this long after impact to count as the final pose
    val maxFinishHoldMs: Long = 1500,    // stop waiting for the golfer to relax after this
    val maxFollowMs: Long = 2500,
    val prePadMs: Long = 250,            // the brief's example pads about 270 ms and 220 ms
    val postPadMs: Long = 250,
    val faceOnShoulderSpan: Double = 0.55, // torso; shoulders at least this wide at address means face-on
    val downLineShoulderSpan: Double = 0.35, // torso; at most this means down-the-line; between is left out
    val handOffset: Double = 0.2,        // torso; smaller sideways hand offset than this can't give handedness
    val idlePoseIntervalMs: Long = 200,  // low-rate pose while nothing's happening; stillness must stay visible
    val motionThreshold: Double = 0.012, // mean brightness change (0..1) that counts as movement
    val detectionDelayMs: Long = 1000,   // allowance for pose lag and dropped frames on a phone; measure it
    val bufferMs: Long = 9000,
) {
    /** Detection ends after the swing does, so the buffer must still hold the swing's start by then. */
    val longestSwingMs: Long
        get() = prePadMs + maxBackswingMs + maxDownswingMs + maxFollowMs + maxFinishHoldMs + postPadMs + detectionDelayMs

    init {
        require(bufferMs >= longestSwingMs) {
            "bufferMs $bufferMs is shorter than the longest swing $longestSwingMs; clip starts would be lost"
        }
    }
}
