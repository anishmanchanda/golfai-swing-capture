package golfai

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs
import kotlin.random.Random

/** Synthetic motion only. These tests prove the logic, not real-world accuracy. */
class SwingDetectorTest {
    private val torso = 200.0
    private val addressY = 600.0

    /** Hand height in torso lengths above address, as (time ms, rise) points joined by straight lines. */
    private fun sequence(
        points: List<Pair<Long, Double>>,
        fps: Int,
        hipX: (Long) -> Double = { 300.0 },
        mirror: Boolean = false,
        jitterPx: Double = 1.5,
    ): List<PoseFrame> {
        val random = Random(7)
        fun noise() = random.nextDouble(-jitterPx, jitterPx)
        val end = points.last().first
        return (0..end * fps / 1000).map { i ->
            val t = i * 1000 / fps
            val hipCentre = hipX(t)
            fun x(offset: Double) = if (mirror) 1000 - (hipCentre + offset) else hipCentre + offset
            val handY = addressY - rise(points, t) * torso + noise()
            PoseFrame(
                tMs = t,
                leftWrist = Pt(x(-10.0) + noise(), handY),
                rightWrist = Pt(x(10.0) + noise(), handY),
                leftShoulder = Pt(x(-60.0), 200.0),
                rightShoulder = Pt(x(60.0), 200.0),
                leftHip = Pt(x(-40.0), 400.0),
                rightHip = Pt(x(40.0), 400.0),
            )
        }
    }

    private fun rise(points: List<Pair<Long, Double>>, t: Long): Double {
        val after = points.indexOfFirst { it.first >= t }
        if (after <= 0) return points.first().second
        val (t0, r0) = points[after - 1]
        val (t1, r1) = points[after]
        return r0 + (r1 - r0) * (t - t0) / (t1 - t0)
    }

    private fun run(frames: List<PoseFrame>): List<DetectedSwing> {
        val detector = SwingDetector()
        return frames.mapNotNull(detector::onFrame) + listOfNotNull(detector.flush())
    }

    private val fullSwing = listOf(
        0L to 0.0, 1000L to 0.0, 1900L to 1.8, 2150L to 0.0, 2500L to 1.6, 3500L to 1.6, 4200L to 0.0, 5000L to 0.0,
    )

    private fun assertNear(label: String, expected: Long, actual: Long, tolerance: Long) =
        assertTrue("$label: expected $expected ± $tolerance, got $actual", abs(expected - actual) <= tolerance)

    @Test fun `full swing is timed at 30 and 60 fps`() {
        for (fps in listOf(30, 60)) {
            val swing = run(sequence(fullSwing, fps)).single()
            val frameMs = 1000L / fps + 1
            assertNear("address $fps", 1000, swing.addressMs, 60)
            assertNear("top $fps", 1900, swing.topMs, 60)
            assertNear("impact $fps", 2150, swing.impactMs, frameMs)
            assertNear("finish $fps", 3500, swing.finishMs, 150)
            assertTrue("clip must start before address", swing.clipStartMs < swing.addressMs)
            assertTrue("clip must end after finish", swing.clipEndMs > swing.finishMs)
        }
    }

    @Test fun `wedge half swing is caught`() {
        val wedge = listOf(0L to 0.0, 1000L to 0.0, 1500L to 0.7, 1700L to 0.0, 2000L to 0.6, 3000L to 0.6, 3600L to 0.0, 4500L to 0.0)
        assertEquals(1, run(sequence(wedge, 30)).size)
    }

    @Test fun `hands stopping short of address height at impact is still a swing`() {
        val short = listOf(0L to 0.0, 1000L to 0.0, 1900L to 1.8, 2150L to 0.1, 2500L to 1.6, 3500L to 1.6, 4200L to 0.0)
        val swing = run(sequence(short, 30)).single()
        assertNear("impact", 2150, swing.impactMs, 40)
    }

    @Test fun `waggles are not swings`() {
        val waggle = listOf(
            0L to 0.0, 1000L to 0.0, 1300L to 0.25, 1600L to 0.0, 1900L to 0.25, 2200L to 0.0,
            2500L to 0.25, 2800L to 0.0, 4000L to 0.0,
        )
        assertEquals(emptyList<DetectedSwing>(), run(sequence(waggle, 30)))
    }

    @Test fun `someone walking past is not a swing`() {
        val moves = listOf(0L to 0.0, 1000L to 0.0, 1900L to 1.8, 2150L to 0.0, 2500L to 1.6, 3500L to 1.6)
        val walking = sequence(moves, 30, hipX = { 100 + it * 0.3 })
        assertEquals(emptyList<DetectedSwing>(), run(walking))
    }

    @Test fun `lowering the hands slowly is not a swing`() {
        val slow = listOf(0L to 0.0, 1000L to 0.0, 1800L to 1.5, 2800L to 0.0, 3000L to 1.0, 4000L to 1.0)
        assertEquals(emptyList<DetectedSwing>(), run(sequence(slow, 30)))
    }

    @Test fun `one bad pose frame is not a swing`() {
        val frames = sequence(listOf(0L to 0.0, 3000L to 0.0), 30).toMutableList()
        val glitch = frames[45]
        frames[45] = glitch.copy(
            leftWrist = Pt(glitch.leftWrist.x, addressY - 2 * torso),
            rightWrist = Pt(glitch.rightWrist.x, addressY - 2 * torso),
        )
        assertEquals(emptyList<DetectedSwing>(), run(frames))
    }

    @Test fun `two swings in a row are two clips`() {
        val shifted = fullSwing.map { (t, r) -> t + 5000 to r }
        assertEquals(2, run(sequence(fullSwing + shifted.drop(1), 30)).size)
    }

    @Test fun `left-handed golfer times the same`() {
        val right = run(sequence(fullSwing, 30)).single()
        val left = run(sequence(fullSwing, 30, mirror = true)).single()
        assertNear("impact", right.impactMs, left.impactMs, 34)
        assertNear("address", right.addressMs, left.addressMs, 34)
    }

    @Test fun `reduced pose rate still finds the swing`() {
        for (fps in listOf(15, 12, 10, 8)) {
            val swing = run(sequence(fullSwing, fps)).singleOrNull()
            assertTrue("no single swing at $fps fps", swing != null)
            assertNear("impact at $fps fps", 2150, swing!!.impactMs, 1000L / fps + 20)
        }
    }

    @Test fun `a frame that jumps from the top straight past impact still counts`() {
        val top = sequence(fullSwing, 30).first { it.tMs >= 1900 }
        val frames = sequence(fullSwing, 30).filter { it.tMs <= top.tMs || it.tMs >= 2300 }
        assertEquals(1, run(frames).size)
    }

    @Test fun `slowly lowering the hands and raising them again is still not a swing`() {
        val slow = listOf(0L to 0.0, 1000L to 0.0, 1800L to 1.5, 2300L to 0.5, 2900L to 1.5, 4000L to 1.5)
        assertEquals(emptyList<DetectedSwing>(), run(sequence(slow, 10)))
    }

    @Test fun `active is true only during a swing`() {
        val detector = SwingDetector()
        val seen = sequence(fullSwing, 30).map { detector.onFrame(it); it.tMs to detector.active }
        assertTrue(seen.first { it.first >= 500 }.let { !it.second })
        assertTrue(seen.first { it.first >= 1500 }.second)
        assertTrue(seen.last().let { !it.second })
    }

    /** Documents a limit the phone pipeline must respect: see DESIGN.md D6. */
    @Test fun `pose that only wakes at the takeaway misses the swing`() {
        val frames = sequence(fullSwing, 30).filter { it.tMs >= 1000 }
        assertEquals(emptyList<DetectedSwing>(), run(frames))
    }

    @Test fun `low-rate pose during stillness, then full rate, finds the swing`() {
        val frames = sequence(fullSwing, 30).filter { it.tMs >= 1000 || it.tMs % 200 < 34 }
        val swing = run(frames).single()
        assertTrue("address ${swing.addressMs} must not be after takeaway", swing.addressMs <= 1060)
        assertNear("impact", 2150, swing.impactMs, 34)
    }

    @Test fun `session ending in the follow through keeps the swing`() {
        val cut = listOf(0L to 0.0, 1000L to 0.0, 1900L to 1.8, 2150L to 0.0, 2400L to 1.2)
        assertEquals(1, run(sequence(cut, 30)).size)
    }

    @Test fun `losing pose during the backswing abandons it`() {
        val frames = sequence(fullSwing, 30).filterNot { it.tMs in 1300..2600 }
        assertEquals(emptyList<DetectedSwing>(), run(frames))
    }

    @Test(expected = IllegalArgumentException::class)
    fun `a buffer shorter than the longest swing is refused`() {
        Settings(bufferMs = 3000)
    }
}
