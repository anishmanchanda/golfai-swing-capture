package golfai

/**
 * Degrees to turn a back-camera frame clockwise so it's upright on screen. Sensors are mounted
 * differently per phone, and the swing rule assumes up in the image is up in the world.
 */
fun captureRotation(sensorDegrees: Int, displayDegrees: Int): Int = (sensorDegrees - displayDegrees + 360) % 360

/** The hitting area, as fractions of the upright frame. Pose only looks here, so a caddie outside it can't be picked. */
data class Roi(val x: Double = 0.0, val y: Double = 0.0, val w: Double = 1.0, val h: Double = 1.0) {
    /** The same area in the frame as the camera delivers it, before it's turned [rotation] degrees clockwise. */
    fun inSensorFrame(rotation: Int): Roi = when (rotation) {
        90 -> Roi(y, 1 - x - w, h, w)
        180 -> Roi(1 - x - w, 1 - y - h, w, h)
        270 -> Roi(1 - y - h, x, h, w)
        else -> this
    }

    companion object {
        fun parse(text: String?): Roi {
            val v = text?.split(",")?.mapNotNull { it.toDoubleOrNull() }
            return if (v?.size == 4) Roi(v[0], v[1], v[2], v[3]) else Roi()
        }
    }
}
