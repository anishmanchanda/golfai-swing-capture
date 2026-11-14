package golfai

import java.io.File

/**
 * The fast re-test loop: runs the swing rule that ships over cached pose from tools/extract_pose.py.
 *   replay landmarks.csv result.json
 * Doesn't simulate phone speed. Final numbers must come from the phone.
 */
fun main(args: Array<String>) {
    require(args.size in 2..3) { "usage: replay <landmarks.csv> <result.json> [speedWindowMs,stillSpeed]" }
    val session = readLandmarks(File(args[0]))
    val settings = args.getOrNull(2)?.split(",")?.let {
        Settings(speedWindowMs = it[0].toLong(), stillSpeed = it[1].toDouble())
    } ?: Settings()
    val result = replay(session, settings)
    File(args[1]).writeText(result.toJson())
    // Cached pose has no list of decoded frames, so frames here assume a constant fps. The phone uses real frame times.
    val fps = session.fps
    File(File(args[1]).absoluteFile.parentFile, "swings.json").writeText(result.toSwingsJson { t -> fps?.let { Math.round(t * it / 1000) } })
}

class LandmarkSession(val video: String, val fps: Double?, val durationMs: Long?, val frames: List<PoseFrame>)

fun replay(session: LandmarkSession, settings: Settings): SessionResult {
    val detector = SwingDetector(settings)
    val swings = session.frames.mapNotNull(detector::onFrame) + listOfNotNull(detector.flush())
    return SessionResult(
        video = session.video,
        fps = session.fps,
        durationMs = session.durationMs,
        swings = swings.mapIndexed { i, swing -> SwingResult(i + 1, swing) },
    )
}

/**
 * Comment lines hold metadata (# video=a.mp4), then a header, then one row per frame:
 * t_ms, then x,y for left/right wrist, shoulder and hip. Rows with a blank are frames with no usable pose.
 */
fun readLandmarks(file: File): LandmarkSession {
    val meta = HashMap<String, String>()
    val frames = ArrayList<PoseFrame>()
    file.forEachLine { line ->
        when {
            line.startsWith("#") -> line.removePrefix("#").trim().split("=", limit = 2)
                .takeIf { it.size == 2 }?.let { meta[it[0]] = it[1] }
            line.isBlank() || line.startsWith("t_ms") -> Unit
            else -> parseRow(line)?.let(frames::add)
        }
    }
    return LandmarkSession(
        video = meta["video"] ?: file.nameWithoutExtension,
        fps = meta["fps"]?.toDoubleOrNull(),
        durationMs = meta["duration_ms"]?.toLongOrNull(),
        frames = frames,
    )
}

private fun parseRow(line: String): PoseFrame? {
    val cols = line.split(",")
    require(cols.size == 13) { "expected 13 columns, got ${cols.size}: $line" }
    val v = cols.drop(1).map { it.toDoubleOrNull() ?: return null }
    return PoseFrame(
        tMs = cols[0].toLong(),
        leftWrist = Pt(v[0], v[1]), rightWrist = Pt(v[2], v[3]),
        leftShoulder = Pt(v[4], v[5]), rightShoulder = Pt(v[6], v[7]),
        leftHip = Pt(v[8], v[9]), rightHip = Pt(v[10], v[11]),
    )
}
