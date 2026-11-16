package golfai

data class DeviceReport(
    val model: String,
    val fpsProcessed: Double? = null,
    val batteryUsedPct: Double? = null,
    val uploadedMb: Double? = null,
    val fullVideoMb: Double? = null,
)

data class SwingResult(
    val swingId: Int,
    val swing: DetectedSwing,
    val clip: String? = null,
    val view: String? = null,
    val handedness: String? = null,
    val net: NetEvents? = null,
)

/** Experimental: SwingNet v6 run on the saved clip on the phone, and what it cost. [eventsMs] follows [EVENTS]' order. */
data class NetEvents(val eventsMs: List<Long>?, val frames: Int, val decodeMs: Long, val cnnMs: Long, val seqMs: Long, val error: String? = null)

/**
 * The 8 events, each a fixed distance from one of the rule's three anchors (address, top, impact). Anchors and
 * distances were fitted on the owner's 18 old blind swings; confidence is the share within 2 frames of the owner's
 * mark on 56 new ones (tools/rule_offsets.py, results/swingnet_ft/rule_event_times.md). Top is the rule's own.
 * Finish uses impact + 674 ms, an anchor picked after seeing the new swings, so its 0.48 is optimistic.
 */
class EventRule(val name: String, val anchor: (DetectedSwing) -> Long, val offsetMs: Long, val confidence: Double, val method: String)

val EVENTS = listOf(
    EventRule("address", { it.addressMs }, -266, 0.29, "rule address - 266 ms"),
    EventRule("toe_up", { it.addressMs }, 167, 0.43, "rule address + 167 ms"),
    EventRule("mid_backswing", { it.topMs }, -240, 0.58, "rule top - 240 ms"),
    EventRule("top", { it.topMs }, 0, 0.75, "rule top (hands highest)"),
    EventRule("mid_downswing", { it.impactMs }, -66, 0.75, "rule impact - 66 ms"),
    EventRule("impact", { it.impactMs }, 33, 0.63, "rule impact + 33 ms"),
    EventRule("mid_follow_through", { it.impactMs }, 114, 0.32, "rule impact + 114 ms"),
    EventRule("finish", { it.impactMs }, 674, 0.48, "rule impact + 674 ms"),
)

/**
 * The 8 times kept in order and inside the clip. They are fixed offsets from three anchors, so on a short backswing
 * two can cross (toe-up after mid-backswing on 7% of the vivo's swings, 15 Nov runs). The rule's own top (index 3)
 * stays put: earlier events may not come after it, later ones may not come before it.
 */
fun orderedEventTimes(raw: List<Long>, clipStartMs: Long, clipEndMs: Long): List<Long> {
    val t = raw.toMutableList()
    for (i in 2 downTo 0) t[i] = minOf(t[i], t[i + 1])
    for (i in 4 until t.size) t[i] = maxOf(t[i], t[i - 1])
    return t.map { it.coerceIn(clipStartMs, clipEndMs) }
}

/**
 * The brief's result file. Anything unknown is left out, as the brief requires.
 * "toe_up" and "mid_follow_through" are never written yet: they depend on the club shaft,
 * which body pose can't see.
 */
data class SessionResult(
    val video: String,
    val fps: Double? = null,
    val durationMs: Long? = null,
    val device: DeviceReport? = null,
    val swings: List<SwingResult> = emptyList(),
) {
    fun toJson(): String = obj(
        "video" to video, "fps" to fps, "duration_ms" to durationMs,
        "device" to device?.let {
            RawJson(obj(
                "model" to it.model, "fps_processed" to it.fpsProcessed,
                "battery_used_pct" to it.batteryUsedPct, "uploaded_mb" to it.uploadedMb,
                "full_video_mb" to it.fullVideoMb,
            ))
        },
        "swings" to RawJson(swings.joinToString(",", "[", "]") { swingJson(it) }),
    )

    private fun swingJson(r: SwingResult): String = obj(
        "swing_id" to r.swingId,
        "start_ms" to r.swing.clipStartMs,
        "end_ms" to r.swing.clipEndMs,
        "confidence" to r.swing.confidence,
        "clip" to r.clip,
        "view" to (r.view ?: r.swing.view),
        "handedness" to (r.handedness ?: r.swing.handedness),
        "tempo" to r.swing.tempo,
        "events_ms" to RawJson(obj(
            "address" to r.swing.addressMs,
            "mid_backswing" to r.swing.midBackswingMs,
            "top" to r.swing.topMs,
            "mid_downswing" to r.swing.midDownswingMs,
            "impact" to r.swing.impactMs,
            "finish" to r.swing.finishMs,
        )),
    )

    /**
     * The curveball's manifest (swings.json): all 8 events with t_ms, frame, confidence and status, nulls with a reason,
     * our own fields prefixed x_. result.json above stays the rule's raw times, for the comparison tools.
     * [frameOf] gives the zero-based decoded frame nearest a time.
     */
    fun toSwingsJson(frameOf: (Long) -> Long?): String = full(*listOfNotNull(
        "video_id" to video.substringBeforeLast('.'),
        "source_video" to video,
        "time_base" to "t_ms is milliseconds from the first frame of the source video, also for trimmed clips; " +
            "frame is the zero-based index of the decoded frame nearest that time",
        "fps" to fps, if (fps == null) "fps_reason" to "no video frames were recorded" else null,
        "duration_ms" to durationMs, if (durationMs == null) "duration_ms_reason" to "no video frames were recorded" else null,
        "calibration" to RawJson(full(
            "swing_confidence" to "a 0-1 score from backswing height, downswing speed and how the swing ended; not a calibrated probability",
            "event_confidence" to "share of swings whose event fell within 2 frames of one person's mark: 56 held-out swings, " +
                "4 videos, iPad pose (results/swingnet_ft/rule_event_times.md); the same for every swing; finish is optimistic",
        )),
        "swings" to RawJson(swings.joinToString(",", "[", "]") { manifestSwing(it, frameOf) }),
        "x_device" to device?.let { RawJson(obj("model" to it.model, "fps_processed" to it.fpsProcessed, "battery_used_pct" to it.batteryUsedPct, "uploaded_mb" to it.uploadedMb, "full_video_mb" to it.fullVideoMb)) },
    ).toTypedArray())

    private val MOVED = "; moved to keep the 8 events in order and inside the clip"
    private val NO_FRAMES = "frame times weren't available for this run (a replay of cached pose); t_ms is exact"

    private fun manifestSwing(r: SwingResult, frameOf: (Long) -> Long?): String {
        val s = r.swing
        val view = r.view ?: s.view
        val hand = r.handedness ?: s.handedness
        val fields = mutableListOf<Pair<String, Any?>>(
            "swing_id" to "swing_%03d".format(r.swingId), "order" to r.swingId,
            "start_ms" to s.clipStartMs, "end_ms" to s.clipEndMs,
            "start_frame" to frameOf(s.clipStartMs), "end_frame" to frameOf(s.clipEndMs),
            "confidence" to s.confidence,
            "classification" to "unknown",
            "classification_reason" to "shot or practice needs ball contact, which body pose can't see",
            "clip_path" to r.clip,
            "camera_view" to view, "handedness" to hand,
        )
        if (frameOf(s.clipStartMs) == null) fields += "frames_reason" to NO_FRAMES
        if (r.clip == null) fields += "clip_path_reason" to "clip not saved: its start had left the buffer, or writing it failed"
        if (view == null) fields += "camera_view_reason" to "shoulder width at address was between face-on and down-the-line"
        if (hand == null) fields += "handedness_reason" to "the hands were too close to the body's midline to tell"
        fields += "review" to RawJson(full("status" to "unreviewed", "by" to null, "note" to "a person's accept or reject goes here; it never changes the AI fields"))
        val raw = EVENTS.map { it.anchor(s) + it.offsetMs }
        val times = orderedEventTimes(raw, s.clipStartMs, s.clipEndMs)
        fields += "events" to RawJson(full(*EVENTS.mapIndexed { i, e ->
            val t = times[i]
            val frame = frameOf(t)
            val moved = t != raw[i]
            e.name to RawJson(full(*listOfNotNull(
                "t_ms" to t, "frame" to frame, if (frame == null) "frame_reason" to NO_FRAMES else null,
                "confidence" to e.confidence,
                "status" to if (e.offsetMs == 0L && !moved) "detected" else "estimated",
                "x_method" to if (moved) e.method + MOVED else e.method,
                if (moved) "x_moved" to true else null,
            ).toTypedArray()))
        }.toTypedArray()))
        fields += "x_tempo" to s.tempo
        fields += "x_short_finish" to s.shortFinish
        r.net?.let { n ->
            fields += "x_swingnet" to RawJson(full(
                "note" to "experimental: SwingNet v6 on the saved clip, on the phone (CC BY-NC 4.0); the events above are still the rule's",
                "events_ms" to n.eventsMs?.let { t -> RawJson(full(*EVENTS.mapIndexed { i, e -> e.name to t[i] }.toTypedArray())) },
                "error" to n.error,
                "frames" to n.frames, "decode_ms" to n.decodeMs, "cnn_ms" to n.cnnMs, "seq_ms" to n.seqMs,
            ))
        }
        return full(*fields.toTypedArray())
    }

    private class RawJson(val text: String)

    private fun obj(vararg fields: Pair<String, Any?>): String =
        fields.filter { it.second != null }
            .joinToString(",", "{", "}") { (key, value) -> "${quote(key)}:${render(value!!)}" }

    /** Keeps nulls: the curveball wants missing values written as null, with a reason. */
    private fun full(vararg fields: Pair<String, Any?>): String =
        fields.joinToString(",", "{", "}") { (key, value) -> "${quote(key)}:${value?.let(::render) ?: "null"}" }

    private fun render(value: Any): String = when (value) {
        is RawJson -> value.text
        is String -> quote(value)
        is Double -> "%.3f".format(java.util.Locale.ROOT, value).trimEnd('0').trimEnd('.')
        else -> value.toString()
    }

    private fun quote(text: String): String = buildString {
        append('"')
        for (c in text) when {
            c == '"' -> append("\\\"")
            c == '\\' -> append("\\\\")
            c < ' ' -> append("\\u%04x".format(c.code))
            else -> append(c)
        }
        append('"')
    }
}
