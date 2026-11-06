package golfai

import kotlin.math.abs

data class SwingLook(val view: String?, val handedness: String?)

/**
 * Camera view from how wide the shoulders look at address, handedness from where the hands go.
 * Anything ambiguous is left null, so the result file leaves it out instead of guessing.
 *
 * Face-on: a right-hander's target is on the image right, so the backswing takes the hands image-left.
 * Down-the-line: a right-hander faces image-right, so at address the hands sit image-right of the hips.
 */
fun classifyView(address: PoseFrame?, top: PoseFrame?, s: Settings = Settings()): SwingLook {
    if (address == null || top == null || address.torso <= 0.0) return SwingLook(null, null)
    val span = abs(address.leftShoulder.x - address.rightShoulder.x) / address.torso
    return when {
        span >= s.faceOnShoulderSpan -> {
            val offset = (top.hands.x - top.hips.x) / top.torso
            SwingLook("face_on", handedness(-offset, s))
        }
        span <= s.downLineShoulderSpan -> {
            val offset = (address.hands.x - address.hips.x) / address.torso
            SwingLook("down_the_line", handedness(offset, s))
        }
        else -> SwingLook(null, null)
    }
}

private fun handedness(rightHandedOffset: Double, s: Settings) = when {
    rightHandedOffset >= s.handOffset -> "right"
    rightHandedOffset <= -s.handOffset -> "left"
    else -> null
}
