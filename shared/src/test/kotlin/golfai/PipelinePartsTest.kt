package golfai

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File

class RollingBufferTest {
    /** 30 fps with a keyframe every second. */
    private fun fill(buffer: RollingBuffer, seconds: Int) {
        for (i in 0 until seconds * 30) {
            buffer.add(EncodedSample(i * 1_000_000L / 30, isKey = i % 30 == 0, data = ByteArray(10)))
        }
    }

    @Test fun `always starts on a keyframe and covers the window`() {
        val buffer = RollingBuffer(windowUs = 5_000_000)
        fill(buffer, 20)
        val newest = 599 * 1_000_000L / 30
        assertTrue(buffer.oldestUs!! <= newest - 5_000_000)
        assertTrue("held more than one extra keyframe gap", buffer.oldestUs!! > newest - 6_000_000)
        assertEquals(0L, buffer.oldestUs!! % 1_000_000)
    }

    @Test fun `byte count matches what is held`() {
        val buffer = RollingBuffer(windowUs = 5_000_000)
        fill(buffer, 20)
        assertEquals(buffer.size * 10L, buffer.bytes)
    }

    @Test fun `a clip starts at the keyframe before the request, never after`() {
        val buffer = RollingBuffer(windowUs = 5_000_000)
        fill(buffer, 20)
        val clip = buffer.from(17_500_000)!!
        assertEquals(17_000_000L, clip.first().ptsUs)
        assertTrue(clip.first().isKey)
    }

    @Test fun `asking for a moment already evicted is refused, not silently late`() {
        val buffer = RollingBuffer(windowUs = 5_000_000)
        fill(buffer, 20)
        assertNull(buffer.from(2_000_000))
    }

    @Test fun `samples before the first keyframe are ignored`() {
        val buffer = RollingBuffer(windowUs = 5_000_000)
        buffer.add(EncodedSample(0, isKey = false, data = ByteArray(10)))
        assertEquals(0, buffer.size)
    }
}

class ResultFileTest {
    private val swing = DetectedSwing(12310, 13300, 13560, 14400, 12060, 14650, 0.9)

    @Test fun `unknown values are left out`() {
        val json = SessionResult("a.mp4", swings = listOf(SwingResult(1, swing))).toJson()
        assertFalse(json.contains("view"))
        assertFalse(json.contains("device"))
        assertFalse(json.contains("toe_up"))
        assertTrue(json.contains("\"impact\":13560"))
        assertTrue(json.contains("\"start_ms\":12060"))
    }

    @Test fun `swings json has all 8 events, real frames and nulls with a reason`() {
        val json = SessionResult("a.mp4", fps = 30.0, swings = listOf(SwingResult(1, swing))).toSwingsJson { it / 10 }
        for (e in listOf("address", "toe_up", "mid_backswing", "top", "mid_downswing", "impact", "mid_follow_through", "finish"))
            assertTrue(e, json.contains("\"$e\":{\"t_ms\":"))
        assertTrue(json, json.contains("\"video_id\":\"a\""))
        assertTrue(json, json.contains("\"swing_id\":\"swing_001\",\"order\":1"))
        assertTrue(json, json.contains("\"start_ms\":12060,\"end_ms\":14650,\"start_frame\":1206,\"end_frame\":1465"))
        assertTrue(json, json.contains("\"impact\":{\"t_ms\":13593,\"frame\":1359,\"confidence\":0.63,\"status\":\"estimated\""))
        assertTrue(json, json.contains("\"top\":{\"t_ms\":13300,\"frame\":1330,\"confidence\":0.75,\"status\":\"detected\""))
        assertTrue(json, json.contains("\"clip_path\":null"))
        assertTrue(json, json.contains("\"clip_path_reason\":"))
        assertTrue(json, json.contains("\"camera_view\":null") && json.contains("\"camera_view_reason\":"))
        assertTrue(json, json.contains("\"review\":{\"status\":\"unreviewed\""))
        assertTrue(json, json.contains("\"x_short_finish\":false"))
    }

    @Test fun `events stay in order around the top and inside the clip`() {
        // A short backswing: address + 167 lands after top - 240, and finish runs past the clip.
        val short = DetectedSwing(13000, 13300, 13560, 14400, 12250, 14200, 0.9)
        val raw = EVENTS.map { it.anchor(short) + it.offsetMs }
        assertTrue(raw[1] > raw[2])
        val t = orderedEventTimes(raw, short.clipStartMs, short.clipEndMs)
        assertEquals(t.sorted(), t)
        assertEquals(13300L, t[3])
        assertEquals(raw[2], t[1])
        assertEquals(14200L, t[7])
        val json = SessionResult("a.mp4", fps = 30.0, swings = listOf(SwingResult(1, short))).toSwingsJson { it / 10 }
        assertTrue(json, json.contains("\"toe_up\":{\"t_ms\":13060,"))
        assertTrue(json, json.contains("moved to keep the 8 events in order") && json.contains("\"x_moved\":true"))
        // An ordinary swing is untouched.
        val usual = EVENTS.map { it.anchor(swing) + it.offsetMs }
        assertEquals(usual.drop(1), orderedEventTimes(usual, 0, 99999).drop(1))
    }

    @Test fun `text is escaped and numbers use a dot`() {
        val json = SessionResult(
            "a\"b.mp4",
            device = DeviceReport("Redmi", fpsProcessed = 28.5),
        ).toJson()
        assertTrue(json, json.contains("a\\\"b.mp4"))
        assertTrue(json, json.contains("\"fps_processed\":28.5"))
    }
}

class ReplayTest {
    @Test fun `csv metadata and blank pose rows are handled`() {
        val file = File.createTempFile("landmarks", ".csv").apply { deleteOnExit() }
        file.writeText(
            """
            # video=range.mp4
            # fps=30
            # duration_ms=1000
            t_ms,lwx,lwy,rwx,rwy,lsx,lsy,rsx,rsy,lhx,lhy,rhx,rhy
            0,1,2,3,4,5,6,7,8,9,10,11,12
            33,,,,,,,,,,,,
            """.trimIndent(),
        )
        val session = readLandmarks(file)
        assertEquals("range.mp4", session.video)
        assertEquals(1000L, session.durationMs)
        assertEquals(1, session.frames.size)
        assertEquals(Pt(1.0, 2.0), session.frames[0].leftWrist)
    }
}
