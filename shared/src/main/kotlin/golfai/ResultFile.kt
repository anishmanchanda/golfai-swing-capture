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
)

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

    private class RawJson(val text: String)

    private fun obj(vararg fields: Pair<String, Any?>): String =
        fields.filter { it.second != null }
            .joinToString(",", "{", "}") { (key, value) -> "${quote(key)}:${render(value!!)}" }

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
