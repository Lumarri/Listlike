package app.listlike.listlike

import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.provider.MediaStore
import android.system.Os
import android.system.OsConstants
import android.util.Log
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap

/** Publishes each completed audio independently; completed files survive cancellation. */
class PlaylistDownloader(
    private val context: Context,
    private val progress: (Map<String, Any>) -> Unit,
) {
    private class Control(val work: File) {
        var process: Process? = null
        var ready = false
        var isolated = false
        var pid = 0
        @Volatile var paused = false
    }

    companion object {
        private val active = ConcurrentHashMap<String, Control>()
    }

    private fun signal(control: Control, pause: Boolean) {
        val process = checkNotNull(control.process)
        check(control.isolated && control.pid > 1 && process.isAlive) { "No se puede pausar esta descarga." }
        Os.kill(-control.pid, if (pause) OsConstants.SIGSTOP else OsConstants.SIGCONT)
    }

    fun setPaused(id: String, pause: Boolean): Boolean {
        val control = active[id] ?: return false
        synchronized(control) {
            if (!control.ready || File(control.work, "cancel").exists()) return false
            if (control.paused != pause) signal(control, pause)
            control.paused = pause
        }
        return true
    }

    fun cancel(id: String): Boolean {
        val control = active[id] ?: return false
        synchronized(control) {
            if (control.ready && control.paused) {
                try { signal(control, false) } catch (_: Exception) { }
            }
            control.paused = false
            File(control.work, "cancel").writeText("")
        }
        return true
    }

    @Suppress("UNCHECKED_CAST")
    fun download(args: Map<String, Any?>, wasCancelled: () -> Boolean): Map<String, Any> {
        val id = args["id"] as String
        require(Regex("[0-9]+").matches(id))
        val title = args["title"] as String
        val format = args["format"] as? String ?: "mp3"
        require(format in setOf("mp3", "m4a", "wav"))
        val tracks = args["tracks"] as List<Map<String, Any?>>
        require(tracks.isNotEmpty() && tracks.size <= 500)
        val work = File(context.cacheDir, "playlist-downloads/$id").apply { mkdirs() }
        val control = Control(work)
        active[id] = control
        // A cancel can arrive while the bundled runtime is initializing.
        if (wasCancelled()) File(work, "cancel").writeText("")
        val stamp = SimpleDateFormat("yyyy-MM-dd_HH-mm-ss-SSS", Locale.ROOT).format(Date())
        val relative = "Download/Listlike/${safeName(title).take(65)} - $stamp/"
        val displayPath = relative.replaceFirst("Download/", "Descargas/").trimEnd('/')
        val files = sortedMapOf<Int, JSONObject>()
        val failures = sortedMapOf<Int, String>()
        val fractions = DoubleArray(tracks.size)
        val phases = mutableMapOf<Int, String>()
        var bytes = 0L
        var process: Process? = null
        fun cancelled() = File(work, "cancel").exists()
        fun update() {
            progress(mapOf("id" to id, "path" to displayPath,
                "progress" to fractions.average().coerceIn(0.0, 1.0),
                "completed" to files.size, "bytes" to bytes,
                "phase" to phases.entries.sortedBy { it.key }.joinToString("\n") { (index, phase) ->
                    "$phase: ${tracks[index]["title"]}"
                }))
        }
        try {
            val input = JSONArray()
            for ((index, track) in tracks.withIndex()) {
                val item = JSONObject(track)
                val url = track["audioUrl"] as? String ?: track["sourceUrl"] as? String ?: ""
                if (args["demo"] == true && Regex("asset:audio/session_[0-3]_[0-2]\\.wav").matches(url)) {
                    val local = File(work, "sample-$index.wav")
                    context.assets.open("flutter_assets/assets/${url.removePrefix("asset:")}").use { source ->
                        local.outputStream().use { source.copyTo(it) }
                    }
                    item.put("localPath", local.absolutePath)
                } else {
                    val uri = Uri.parse(url)
                    require(uri.scheme == "https" && !uri.host.isNullOrEmpty() && uri.userInfo.isNullOrEmpty())
                }
                input.put(item)
            }
            val base = File(context.noBackupFilesDir, "youtubedl-android")
            val native = context.applicationInfo.nativeLibraryDir
            val script = File(work, "engine.py")
            context.assets.open("listlike_engine.py").use { inputStream -> script.outputStream().use { inputStream.copyTo(it) } }
            val config = JSONObject().put("work", work.absolutePath)
                .put("cache", File(context.cacheDir, "media-cache").absolutePath)
                .put("tracks", input).put("format", format)
                .put("workers", if (Runtime.getRuntime().availableProcessors() >= 4) 3 else 2)
                .put("ffmpeg", "$native/libffmpeg.so").put("quickjs", "$native/libqjs.so")
                .put("ytDlp", File(base, "yt-dlp/yt-dlp").absolutePath)
            val configFile = File(work, "request.json").apply { writeText(config.toString()) }
            val errorFile = File(work, "stderr.log")
            val builder = ProcessBuilder("$native/libpython.so", "-u", script.absolutePath, configFile.absolutePath)
                .redirectError(errorFile)
            builder.environment().apply {
                put("LD_LIBRARY_PATH", listOf("python", "ffmpeg", "aria2c").joinToString(":") {
                    File(base, "packages/$it/usr/lib").absolutePath
                })
                put("PYTHONHOME", File(base, "packages/python/usr").absolutePath)
                put("SSL_CERT_FILE", File(base, "packages/python/usr/etc/tls/cert.pem").absolutePath)
                put("PATH", System.getenv("PATH").orEmpty() + ":$native")
                put("TMPDIR", context.cacheDir.absolutePath)
                put("PYTHONIOENCODING", "utf-8")
                put("PYTHONUTF8", "1")
            }
            update()
            process = builder.start()
            synchronized(control) { control.process = process }
            process.inputStream.bufferedReader().useLines { lines ->
                lines.forEach { line ->
                    if (!line.startsWith("{")) return@forEach
                    val event = JSONObject(line)
                    val index = event.optInt("index", -1)
                    when (event.optString("event")) {
                        "ready" -> synchronized(control) {
                            control.isolated = event.optBoolean("isolated")
                            control.pid = event.optInt("pid")
                            control.ready = true
                        }
                        "progress" -> if (index in tracks.indices && !cancelled()) {
                            fractions[index] = maxOf(fractions[index], event.optDouble("fraction", 0.0).coerceIn(0.0, .95))
                            phases[index] = event.optString("phase")
                            update()
                        }
                        "file" -> if (index in tracks.indices) {
                            val ack = JSONObject()
                            try {
                                check(!cancelled()) { "Descarga cancelada." }
                                val audio = File(event.getString("path"))
                                require(audio.canonicalPath.startsWith(work.canonicalPath + File.separator))
                                check(audio.isFile && audio.length() in 1..(2L * 1024 * 1024 * 1024)) { "El archivo de audio no es válido o supera los 2 GB." }
                                val track = tracks[index]
                                val name = "${(index + 1).toString().padStart(3, '0')} - ${safeName("${track["artist"]} - ${track["title"]}")}.$format"
                                publish(relative, name, when (format) {
                                    "mp3" -> "audio/mpeg"; "wav" -> "audio/wav"; else -> "audio/mp4"
                                }, audio.inputStream(), ::cancelled) { control.paused }
                                bytes += audio.length()
                                files[index] = JSONObject().put("file", name)
                                    .put("requestedTitle", track["title"]).put("requestedArtist", track["artist"])
                                    .put("originalUrl", track["sourceUrl"] ?: track["audioUrl"] ?: "")
                                    .put("audioTitle", event.optString("audioTitle")).put("audioUrl", event.optString("audioUrl"))
                                    .put("coverEmbedded", event.optBoolean("hasArtwork"))
                                    .put("lyricsEmbedded", event.optBoolean("hasLyrics"))
                                if (!event.isNull("lyricsPath")) {
                                    try {
                                        val lyrics = File(event.getString("lyricsPath"))
                                        require(lyrics.canonicalPath.startsWith(work.canonicalPath + File.separator))
                                        require(lyrics.isFile && lyrics.length() in 1..(512L * 1024))
                                        val lyricsName = name.removeSuffix(".$format") + ".lrc"
                                        publish(relative, lyricsName, "text/plain", lyrics.inputStream(), ::cancelled) { control.paused }
                                        files[index]?.put("lyricsFile", lyricsName)
                                    } catch (error: Exception) { Log.w("ListlikeMedia", "Could not save lyrics", error) }
                                }
                                fractions[index] = 1.0
                                phases.remove(index)
                                ack.put("ok", true)
                                Log.i("ListlikeMedia", "Saved $format track ${index + 1}: ${event.optDouble("seconds")} s")
                                update()
                            } catch (error: Exception) {
                                ack.put("ok", false).put("error", error.message ?: "No se pudo guardar la canción.")
                            } finally {
                                val temporary = File(work, "ack-$index.tmp")
                                temporary.writeText(ack.toString())
                                check(temporary.renameTo(File(work, "ack-$index.json"))) { "No se pudo confirmar el guardado." }
                            }
                        }
                        "error" -> if (index in tracks.indices) {
                            failures[index] = event.optString("message").takeLast(700)
                            fractions[index] = 1.0
                            phases.remove(index)
                            update()
                        }
                        "fatal" -> throw IllegalStateException(event.optString("message"))
                    }
                }
            }
            val exit = process.waitFor()
            if (!cancelled() && exit != 0) {
                throw IllegalStateException("El motor se detuvo. ${errorFile.takeIf { it.exists() }?.readText()?.takeLast(500).orEmpty()}")
            }
            if (!cancelled() && files.isEmpty()) {
                throw IllegalStateException(failures.values.firstOrNull() ?: "No se pudo descargar ninguna canción.")
            }
            return mapOf("path" to displayPath, "completed" to files.size, "bytes" to bytes,
                "failed" to failures.size, "cancelled" to cancelled())
        } finally {
            process?.let { if (it.isAlive) { cancel(id); it.waitFor(3, java.util.concurrent.TimeUnit.SECONDS); it.destroy() } }
            if (files.isNotEmpty()) {
                try {
                    val m3u = StringBuilder("#EXTM3U\n#PLAYLIST:${title.replace('\n', ' ')}\n")
                    for ((index, entry) in files) {
                        val track = tracks[index]
                        m3u.append("#EXTINF:${track["durationSeconds"] ?: -1},${track["artist"]} - ${track["title"]}\n${entry.getString("file")}\n")
                    }
                    fun text(name: String, mime: String, content: String) = publish(relative, name, mime, content.byteInputStream(), { false })
                    text("playlist.m3u", "audio/x-mpegurl", m3u.toString())
                    text("fuentes.json", "application/json", JSONArray(files.values.toList()).toString(2))
                    text("LEEME.txt", "text/plain", "Listlike — $title\n${files.size}/${tracks.size} canciones guardadas.\n" +
                        "Formato: ${format.uppercase()}. ${if (format == "mp3") "320 kb/s." else if (format == "wav") "PCM de 16 bits, 44.1 kHz, estéreo." else "Audio M4A."}\n" +
                        "Spotify y Deezer son referencias: el audio se busca en YouTube y puede ser otra versión.\n" +
                        (if (cancelled()) "Descarga cancelada. Las canciones completadas se conservaron.\n" else "") +
                        failures.entries.joinToString("\n") { (i, error) -> "${tracks[i]["title"]}: $error" })
                } catch (error: Exception) { Log.w("ListlikeMedia", "Could not save playlist report", error) }
            }
            active.remove(id)
            work.deleteRecursively()
        }
    }

    private fun publish(relative: String, name: String, mime: String, source: java.io.InputStream, cancelled: () -> Boolean, paused: () -> Boolean = { false }) {
        var uri: Uri? = null
        try {
            uri = context.contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, name)
                put(MediaStore.MediaColumns.MIME_TYPE, mime)
                put(MediaStore.MediaColumns.RELATIVE_PATH, relative)
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }) ?: throw IllegalStateException("No se pudo crear el archivo en Descargas.")
            source.use { input -> context.contentResolver.openOutputStream(uri)?.use { output ->
                val buffer = ByteArray(128 * 1024)
                while (true) {
                    while (paused() && !cancelled()) Thread.sleep(100)
                    check(!cancelled()) { "Descarga cancelada." }
                    val count = input.read(buffer)
                    if (count < 0) break
                    output.write(buffer, 0, count)
                }
            } ?: throw IllegalStateException("No se pudo guardar el archivo.") }
            check(!cancelled()) { "Descarga cancelada." }
            context.contentResolver.update(uri, ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }, null, null)
            uri = null
        } finally {
            source.close()
            uri?.let { context.contentResolver.delete(it, null, null) }
        }
    }

    private fun safeName(value: String) = value.replace(Regex("[\\\\/:*?\"<>|\\p{Cntrl}]"), " ")
        .trim().trim('.').take(100).ifBlank { "Playlist" }
}
