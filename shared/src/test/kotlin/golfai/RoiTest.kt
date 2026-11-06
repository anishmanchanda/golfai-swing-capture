package golfai

import org.junit.Assert.assertEquals
import org.junit.Test

class RoiTest {
    private val eps = 1e-9

    @Test fun `common sensor mountings give the expected turn`() {
        assertEquals(0, captureRotation(sensorDegrees = 90, displayDegrees = 90))
        assertEquals(180, captureRotation(sensorDegrees = 270, displayDegrees = 90))
        assertEquals(270, captureRotation(sensorDegrees = 0, displayDegrees = 90))
    }

    /** Checks each mapping by turning one sensor-frame point with the same clockwise rule pose uses. */
    @Test fun `the area maps to the same place after turning`() {
        val area = Roi(0.1, 0.2, 0.3, 0.4)
        val centre = Pair(area.x + area.w / 2, area.y + area.h / 2)
        val turn: Map<Int, (Double, Double) -> Pair<Double, Double>> = mapOf(
            0 to { x, y -> x to y },
            90 to { x, y -> (1 - y) to x },
            180 to { x, y -> (1 - x) to (1 - y) },
            270 to { x, y -> y to (1 - x) },
        )
        for ((rotation, apply) in turn) {
            val sensor = area.inSensorFrame(rotation)
            val (x, y) = apply(sensor.x + sensor.w / 2, sensor.y + sensor.h / 2)
            assertEquals("x at $rotation", centre.first, x, eps)
            assertEquals("y at $rotation", centre.second, y, eps)
        }
    }

    @Test fun `quarter turns swap the area's width and height`() {
        val sensor = Roi(0.1, 0.2, 0.3, 0.4).inSensorFrame(90)
        assertEquals(0.4, sensor.w, eps)
        assertEquals(0.3, sensor.h, eps)
    }

    @Test fun `bad text means the whole frame`() {
        assertEquals(Roi(), Roi.parse(null))
        assertEquals(Roi(), Roi.parse("1,2"))
        assertEquals(Roi(0.0, 0.2, 0.62, 0.8), Roi.parse("0,0.2,0.62,0.8"))
    }
}
