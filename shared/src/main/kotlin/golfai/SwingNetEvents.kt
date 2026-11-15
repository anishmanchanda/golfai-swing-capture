package golfai

import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.exp
import kotlin.math.ln
import kotlin.math.tanh

/**
 * The 8 event frames of a saved clip from SwingNet, decoded as tools/swingnet_propose.py --v6 does on the Mac.
 * The image layers run elsewhere (swingnet_cnn.tflite gives 1280 numbers per 160x160 frame); this is the rest:
 * SwingNet's and our fine-tuned sequence layers, events forced into order, and the timing prior on address and finish.
 * Weights come from tools/swingnet_export.py. SwingNet is CC BY-NC 4.0 (github.com/wmcnally/golfdb).
 * Experimental: not wired into the app, and its speed on a phone isn't measured.
 */
class SwingNetEvents(weights: ByteBuffer) {
    private class Lstm(val wih: FloatArray, val whh: FloatArray, val bias: FloatArray)
    private class Head(val fwd: Lstm, val rev: Lstm, val w: FloatArray, val b: FloatArray)

    private val base: Head
    private val tuned: Head

    init {
        val f = weights.order(ByteOrder.LITTLE_ENDIAN).asFloatBuffer()
        fun take(n: Int) = FloatArray(n).also { f.get(it) }
        fun lstm() = Lstm(take(4 * H * IN), take(4 * H * H), take(4 * H))
        fun head() = Head(lstm(), lstm(), take(OUT * 2 * H), take(OUT))
        base = head()
        tuned = head()
        require(!f.hasRemaining()) { "swingnet_seq.bin has ${f.remaining()} extra numbers" }
    }

    /** Frame index of each of the 8 events, in order. feats is one row of 1280 per clip frame. */
    fun events(feats: Array<FloatArray>, fps: Double): IntArray {
        val p = probs(base, feats)
        val pt = probs(tuned, feats)
        for (t in p.indices) for (e in 0..2) p[t][e] = pt[t][e] // tuned model for address, toe-up, mid-backswing
        return heldPrior(p, orderedFrames(p), fps)
    }

    internal fun baseProbs(feats: Array<FloatArray>) = probs(base, feats)
    internal fun tunedProbs(feats: Array<FloatArray>) = probs(tuned, feats)

    /** Per-frame probabilities of the 8 events and "no event", in 64-frame chunks as SwingNet was trained. */
    private fun probs(m: Head, feats: Array<FloatArray>): Array<DoubleArray> {
        val out = Array(feats.size) { DoubleArray(OUT) }
        for (from in feats.indices step CHUNK) {
            val to = minOf(from + CHUNK, feats.size)
            val hf = run(m.fwd, feats, from until to)
            val hr = run(m.rev, feats, (from until to).reversed())
            for (t in from until to) {
                val logit = DoubleArray(OUT)
                for (o in 0 until OUT) {
                    var s = m.b[o]
                    for (k in 0 until H) s += m.w[o * 2 * H + k] * hf[t - from][k] + m.w[o * 2 * H + H + k] * hr[t - from][k]
                    logit[o] = s.toDouble()
                }
                val top = logit.max()
                val sum = logit.sumOf { exp(it - top) }
                for (o in 0 until OUT) out[t][o] = exp(logit[o] - top) / sum
            }
        }
        return out
    }

    /** One LSTM direction over the frames in the given order; returns the hidden state at each frame, indexed from the chunk's first frame. */
    private fun run(l: Lstm, feats: Array<FloatArray>, order: IntProgression): Array<FloatArray> {
        val first = minOf(order.first, order.last)
        val out = arrayOfNulls<FloatArray>(order.count())
        var h = FloatArray(H)
        val c = FloatArray(H)
        val gate = FloatArray(4 * H)
        for (t in order) {
            val x = feats[t]
            for (r in 0 until 4 * H) {
                var s = l.bias[r]
                var i = r * IN
                for (j in 0 until IN) s += l.wih[i++] * x[j]
                i = r * H
                for (k in 0 until H) s += l.whh[i++] * h[k]
                gate[r] = s
            }
            val next = FloatArray(H)
            for (k in 0 until H) { // PyTorch's gate order: input, forget, cell, output
                c[k] = sigmoid(gate[H + k]) * c[k] + sigmoid(gate[k]) * tanh(gate[2 * H + k])
                next[k] = sigmoid(gate[3 * H + k]) * tanh(c[k])
            }
            h = next
            out[t - first] = next
        }
        @Suppress("UNCHECKED_CAST")
        return out as Array<FloatArray>
    }

    private fun sigmoid(x: Float) = 1f / (1f + exp(-x))

    companion object {
        const val IN = 1280
        private const val H = 256
        private const val OUT = 9
        private const val CHUNK = 64
        // weight, typical gap (ms) and spread (ms): address before toe-up, finish after mid-follow-through.
        // Fitted on the owner's marks (tools/swingnet_propose.py HELD_PRIOR).
        private val PRIOR = mapOf(0 to Triple(4.0, 490.0, 104.0), 7 to Triple(8.0, 480.0, 128.0))

        /** The most likely frames for the 8 events given that they happen in order. */
        internal fun orderedFrames(p: Array<DoubleArray>): IntArray {
            val n = p.size
            var score = DoubleArray(n) { ln(p[it][0] + 1e-9) }
            val back = Array(8) { IntArray(n) }
            for (e in 1..7) {
                val next = DoubleArray(n)
                var best = 0
                for (i in 0 until n) {
                    if (score[i] > score[best]) best = i
                    back[e][i] = best
                    next[i] = score[best] + ln(p[i][e] + 1e-9)
                }
                score = next
            }
            val path = IntArray(8)
            path[7] = score.indices.maxByOrNull { score[it] }!!
            for (e in 7 downTo 1) path[e - 1] = back[e][path[e]]
            return path
        }

        /** Re-picks address and finish: the model's probability, pulled towards the usual gap from the neighbouring event. */
        internal fun heldPrior(p: Array<DoubleArray>, frames: IntArray, fps: Double): IntArray {
            val best = frames.copyOf()
            for ((e, prior) in PRIOR) {
                val (weight, gapMs, spreadMs) = prior
                val range = if (e == 0) 0..best[1] - 1 else best[6] + 1..p.size - 1
                if (range.isEmpty()) continue
                best[e] = range.maxByOrNull { f ->
                    val gap = (if (e == 0) best[1] - f else f - best[6]) * 1000 / fps
                    ln(p[f][e] + 1e-4) - weight * 0.5 * ((gap - gapMs) / spreadMs).let { it * it }
                }!!
            }
            return best
        }
    }
}
