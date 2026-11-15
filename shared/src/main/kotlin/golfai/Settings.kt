package golfai

/**
 * Every tunable in one place, so a curveball is a settings change.
 * Lengths marked "torso" are torso lengths, which makes the rule independent of camera distance.
 * Rule v2 values were chosen on the owner's review of lefty16, pro27 and rory40, then frozen before
 * hcp15 and korda24 were scored (labels/review/v2_frozen.json). See docs/DETECTOR_V2.md.
 */
data class Settings(
    val stillSpeed: Double = 0.4,        // torso/s; below this the hands count as still
    val minRise: Double = 0.5,           // torso; hands must rise this far above address (wedges pass)
    val riseWindowMs: Long = 1500,       // the rise must happen within this long; a slow drift upward isn't a takeaway
    val wakeRise: Double = 0.15,         // torso; a rise this big asks for full-rate pose, before minRise is reached
    val settleBand: Double = 0.1,        // torso; address is the last frame this close to the lowest recent height
    val minUpright: Double = 0.65,       // shoulders above hips at address, as a share of torso; bending over scores low
    val topNearFraction: Double = 0.85,  // share of the rise; below this the downswing has begun, at or above is still the top
    val minTopFall: Double = 0.3,        // torso; a smaller dip on the way up or at the top is pose wobble, not the downswing
    val minAddressHeight: Double = -1.0, // torso above hips; hands lower than this at the start are bending to the ground
    val impactBand: Double = 0.2,        // torso above address; hands often stop short of address height
    val reversalFraction: Double = 0.6,  // hands reversing below this share of peak height counts as impact
    // Reported impact moves earlier by lag x (frame gap - fullRateGapMs). Fitted without labels so that thinning the
    // 11 ipad_v4 sessions' pose to 8 fps gives the same impact as full rate (median over 530 band and 143 reversal
    // swings); the same values predict the 15 fps shift. results/golfdb/README.md.
    val bandImpactLag: Double = 0.33,
    val reversalImpactLag: Double = 0.57,
    val fullRateGapMs: Long = 33,
    val minBackswingMs: Long = 250,      // faster than this is a tracking glitch
    val maxBackswingMs: Long = 4000,      // includes holding the club up at the top
    val maxDownswingMs: Long = 700,
    val minDownSpeed: Double = 2.5,      // torso/s; lowering the hands slowly is not a swing
    val maxHipShift: Double = 0.8,       // torso; moving further than this is walking, not swinging
    val maxGapMs: Long = 500,            // longer pose loss abandons a swing before impact
    // Measure speed over this span. Real pose jitter is about 4-8 px a frame (ref 10), so 100 ms read a
    // resting golfer as moving, and more frames found fewer swings (40 at 25 fps, 47 at 15 fps; now 49 and 46).
    val speedWindowMs: Long = 200,
    val minFollowRise: Double = 0.8,     // torso above address; the hands must rise again after impact, or it was a rehearsal
    val followWaitMs: Long = 1200,       // how long after impact they may take to do that
    // torso above address; a swing with no rise after impact still counts if its top was this high. GolfAI counts
    // short-finish swings (reply of 11 Nov). Chosen on johnnyfo29 + ye40, tested on adam22 + johnnydtl29
    // (results/swingnet_ft/short_finish_signal.md); waggles and bends top out near 0.66.
    val shortFinishTopRise: Double = 0.95,
    val relaxedRise: Double = 0.3,       // torso above address; hands back down here means the swing is over
    val relaxedHoldMs: Long = 500,       // hands must stay down this long: a far-away golfer's pose flickers low during the finish
    val gapMinRise: Double = 1.0,        // torso; a swing this big still counts if pose is lost right after impact
    val finishStillMs: Long = 300,       // hands must hold this long after impact to count as the final pose
    val maxFinishHoldMs: Long = 1500,    // stop waiting for the golfer to relax after this
    val maxFollowMs: Long = 2500,
    // The rule's address is about 300 ms after a person's mark (rule_event_times.md), and two blind addresses fell on
    // a clip's first frame with 250 ms, so the clip keeps 750 ms before the rule's address.
    val prePadMs: Long = 750,
    val postPadMs: Long = 250,
    val faceOnShoulderSpan: Double = 0.55, // torso; shoulders at least this wide at address means face-on
    val downLineShoulderSpan: Double = 0.35, // torso; at most this means down-the-line; between is left out
    val handOffset: Double = 0.2,        // torso; smaller sideways hand offset than this can't give handedness
    val idlePoseIntervalMs: Long = 200,  // low-rate pose while nothing's happening; stillness must stay visible
    val motionThreshold: Double = 0.012, // mean brightness change (0..1) that counts as movement
    val detectionDelayMs: Long = 1000,   // allowance for pose lag and dropped frames on a phone; measure it
    val bufferMs: Long = 11000,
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
