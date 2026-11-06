package golfai

import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.nio.file.Files
import java.nio.file.StandardCopyOption

/**
 * Upload queue kept on disk, so nothing is lost when the network drops or the app is killed.
 * Each file is PUT to baseUrl/name, so a repeat overwrites rather than duplicates.
 *
 * ponytail: whole-file retries. Add resumable uploads if clips over mobile data fail too often.
 */
class Outbox(root: File, private val baseUrl: String?) {
    private val pending = File(root, "pending").apply { mkdirs() }
    private val sent = File(root, "sent").apply { mkdirs() }
    private val generation = HashMap<String, Long>()
    private var counter = 0L

    /** Queues a copy of [file]. Queueing a name again replaces what's waiting, as result files do. */
    fun enqueue(file: File, name: String) {
        val temp = File(pending, ".$name.tmp")
        file.copyTo(temp, overwrite = true)
        synchronized(this) {
            Files.move(temp.toPath(), File(pending, name).toPath(), StandardCopyOption.REPLACE_EXISTING)
            generation[name] = ++counter
        }
    }

    val pendingCount: Int get() = waiting().size
    fun sentBytes(prefix: String = ""): Long =
        sent.listFiles { f -> f.name.startsWith(prefix) }.orEmpty().sumOf { it.length() }

    /** Tries everything waiting, clips first. Stops at the first failure; call again later. */
    fun drainOnce(): Int {
        val url = baseUrl ?: return 0
        var uploaded = 0
        for (file in waiting()) {
            val before = synchronized(this) { generation[file.name] }
            if (!put(file, "$url/${file.name}")) return uploaded
            synchronized(this) {
                // A newer version arrived during the upload: keep it waiting.
                if (generation[file.name] == before) {
                    Files.move(file.toPath(), File(sent, file.name).toPath(), StandardCopyOption.REPLACE_EXISTING)
                    uploaded++
                }
            }
        }
        return uploaded
    }

    private fun waiting() = pending.listFiles { f -> !f.name.startsWith(".") }.orEmpty()
        .sortedWith(compareBy({ it.name.endsWith(".json") }, { it.name }))

    private fun put(file: File, target: String): Boolean = try {
        val connection = URL(target).openConnection() as HttpURLConnection
        try {
            connection.requestMethod = "PUT"
            connection.doOutput = true
            connection.connectTimeout = 5_000
            connection.readTimeout = 30_000
            connection.setFixedLengthStreamingMode(file.length())
            file.inputStream().use { input -> connection.outputStream.use { input.copyTo(it) } }
            connection.responseCode in 200..299
        } finally {
            connection.disconnect()
        }
    } catch (_: java.io.IOException) {
        false
    }
}
