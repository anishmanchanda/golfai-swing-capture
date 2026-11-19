package golfai

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder

class SwingNetEventsTest {
    private val dir = File("../data/swingnet/phone") // made by tools/swingnet_export.py; git-ignored, so the test skips without it

    @Test
    fun `matches PyTorch on a real clip`() {
        assumeTrue(File(dir, "swingnet_seq.bin").exists())
        val net = SwingNetEvents(ByteBuffer.wrap(File(dir, "swingnet_seq.bin").readBytes()))
        val raw = ByteBuffer.wrap(File(dir, "fixture_feats.bin").readBytes()).order(ByteOrder.LITTLE_ENDIAN).asFloatBuffer()
        val feats = Array(raw.remaining() / SwingNetEvents.IN) { FloatArray(SwingNetEvents.IN).also { row -> raw.get(row) } }
        val lines = File(dir, "fixture_expected.txt").readLines()
        val expected = lines.drop(2).map { l -> l.split(" ").map { it.toDouble() } }
        assertEquals(expected.size, feats.size)
        assumeTrue(feats.size > 64) // more than one chunk
        var base = net.baseProbs(feats)
        var tuned = net.tunedProbs(feats)
        repeat(3) { // the first run includes JIT warm-up
            val start = System.nanoTime()
            base = net.baseProbs(feats)
            tuned = net.tunedProbs(feats)
            println("sequence layers: ${feats.size} frames in ${(System.nanoTime() - start) / 1_000_000} ms on this machine")
        }
        for (t in feats.indices) for (o in 0 until 9) {
            assertEquals("base frame $t output $o", expected[t][o], base[t][o], 1e-4)
            assertEquals("tuned frame $t output $o", expected[t][9 + o], tuned[t][o], 1e-4)
        }
        assertArrayEquals(lines[1].split(" ").map { it.toInt() }.toIntArray(), net.events(feats, lines[0].toDouble()))
    }

    @Test
    fun `events come out in order and the prior picks the usual gap`() {
        val p = Array(60) { DoubleArray(9) { 0.01 } }
        for ((e, f) in listOf(5, 15, 18, 20, 22, 24, 26, 56).withIndex()) p[f][e] = 0.5
        p[40][2] = 0.9 // a confident mid-backswing after impact must not pull the path out of order
        val path = SwingNetEvents.orderedFrames(p)
        assertArrayEquals(intArrayOf(5, 15, 18, 20, 22, 24, 26, 56), path)
        p[40][7] = 0.5 // two equal finish peaks: 14 frames after mid-follow-through (467 ms) beats 30
        p[0][0] = 0.5  // two equal address peaks: 15 frames before toe-up (500 ms) beats 10
        val held = SwingNetEvents.heldPrior(p, path, 30.0)
        assertEquals(0, held[0])
        assertEquals(40, held[7])
    }
}
