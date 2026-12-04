package app.listlike.listlike

import android.content.Intent
import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import android.util.Log
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLRequest
import com.yausername.ffmpeg.FFmpeg
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.text.Normalizer
import java.util.concurrent.Executors
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.locks.ReentrantReadWriteLock
import kotlin.math.abs
import kotlin.concurrent.read
import kotlin.concurrent.write

class MainActivity : FlutterActivity() {
    private val worker = Executors.newSingleThreadExecutor()
    private val interactiveWorker = Executors.newSingleThreadExecutor()
    private val engineAccess = ReentrantReadWriteLock(true)
    private val cancelled = ConcurrentHashMap.newKeySet<String>()
    private var initialized = false
    private lateinit var channel: MethodChannel
    private lateinit var downloader: PlaylistDownloader

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.listlike/media")
        downloader = PlaylistDownloader(applicationContext) { event ->
            DownloadForegroundService.progress(event)
            runOnUiThread { channel.invokeMethod("progress", event) }
        }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "pause", "resume" -> {
                    val id = call.argument<String>("id")!!
                    val pause = call.method == "pause"
                    try {
                        check(downloader.setPaused(id, pause)) { "La descarga aún no está lista o ya terminó." }
                        DownloadForegroundService.setPaused(id, pause)
                        result.success(null)
                    } catch (error: Exception) {
                        result.error("media", error.message ?: "No se pudo cambiar el estado de la descarga.", null)
                    }
                }
                "cancel" -> {
                    val id = call.argument<String>("id")!!
                    if (!downloader.cancel(id)) {
                        cancelled.add(id)
                        YoutubeDL.getInstance().destroyProcessById(id)
                    }
                    result.success(null)
                }
                "openDownloads" -> {
                    try {
                        startActivity(Intent("android.intent.action.VIEW_DOWNLOADS"))
                        result.success(null)
                    } catch (_: Exception) { result.error("open", "Abre Descargas en tu gestor de archivos.", null) }
                }
                else -> {
                    @Suppress("UNCHECKED_CAST")
                    val args = call.arguments as? Map<String, Any?> ?: emptyMap()
                    if (call.method == "download") {
                        try {
                            if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 2107)
                            }
                            val id = args["id"] as String
                            DownloadForegroundService.begin(applicationContext, id, args["title"] as String,
                                { if (!downloader.cancel(id)) cancelled.add(id) },
                                { paused ->
                                    val changed = downloader.setPaused(id, paused)
                                    if (changed) {
                                        try { channel.invokeMethod("pauseState", mapOf("id" to id, "paused" to paused)) }
                                        catch (_: Exception) { }
                                    }
                                    changed
                                })
                        } catch (error: Exception) {
                            val message = if (error is IllegalStateException && error.message?.contains("playlist") == true)
                                error.message else "No se pudo iniciar la descarga en segundo plano."
                            result.error("media", message, null)
                            return@setMethodCallHandler
                        }
                    }
                    // A whole playlist must never block a play/inspect request.
                    val executor = if (call.method == "download" || call.method == "update") worker else interactiveWorker
                    executor.execute {
                        try {
                            initEngine()
                            val value: Any = if (call.method == "update") engineAccess.write {
                                YoutubeDL.getInstance().updateYoutubeDL(applicationContext, YoutubeDL.UpdateChannel.STABLE)
                                "Motor de descarga actualizado."
                            } else engineAccess.read { when (call.method) {
                                "inspect" -> {
                                    val request = request(args["url"] as String)
                                    request.addOption("--flat-playlist")
                                    request.addOption("--dump-single-json")
                                    request.addOption("--playlist-end", "501")
                                    YoutubeDL.getInstance().execute(request).out
                                }
                                "stream" -> {
                                    val id = args["id"] as String
                                    try {
                                        checkCancelled(id)
                                        val source = args["sourceUrl"] as String
                                        val url = if (source.contains("open.spotify.com/") || source.contains("deezer.com/")) match(args, id) else source
                                        checkCancelled(id)
                                        val request = request(url)
                                        request.addOption("--no-playlist")
                                        request.addOption("-f", "bestaudio/best")
                                        request.addOption("--dump-single-json")
                                        val info = JSONObject(YoutubeDL.getInstance().execute(request, id).out)
                                        checkCancelled(id)
                                        val headers = info.optJSONObject("http_headers") ?: JSONObject()
                                        val audioUrl = info.getString("url")
                                        require(android.net.Uri.parse(audioUrl).scheme == "https")
                                        mapOf("url" to audioUrl, "headers" to headers.keys().asSequence().associateWith { headers.getString(it) })
                                    } finally { cancelled.remove(id) }
                                }
                                "download" -> download(args)
                                else -> throw IllegalArgumentException("Acción desconocida")
                            } }
                            if (call.method == "download") {
                                @Suppress("UNCHECKED_CAST")
                                val summary = value as Map<String, Any>
                                val message = if (summary["cancelled"] == true) "Descarga cancelada"
                                    else if ((summary["failed"] as Number).toInt() > 0) "Descarga terminada con canciones omitidas"
                                    else "Descarga terminada · ${summary["completed"]} canciones guardadas"
                                DownloadForegroundService.finish(args["id"] as String, message)
                            }
                            runOnUiThread { result.success(value) }
                        } catch (e: Exception) {
                            Log.e("ListlikeMedia", "Media operation failed: ${call.method}", e)
                            if (call.method == "download") {
                                DownloadForegroundService.finish(args["id"] as String, friendlyError(e))
                            }
                            runOnUiThread { result.error("media", friendlyError(e), null) }
                        }
                    }
                }
            }
        }
    }

    @Synchronized private fun initEngine() {
        if (initialized) return
        YoutubeDL.getInstance().init(applicationContext)
        initialized = true
        // Updates are explicit: checking GitHub must not delay a pasted playlist.
    }

    private fun request(url: String): YoutubeDLRequest = YoutubeDLRequest(url).apply {
        addOption("--ignore-config")
        addOption("--no-warnings")
        // The wrapper disables yt-dlp's cache unless a directory is explicit.
        addOption("--cache-dir", File(cacheDir, "extractor").absolutePath)
        addOption("--remote-components", "ejs:github")
        addOption("--socket-timeout", "25")
        addOption("--retries", "2")
        addOption("--extractor-retries", "2")
    }

    private fun checkCancelled(id: String) {
        if (cancelled.contains(id)) throw InterruptedException("Descarga cancelada")
    }

    private fun tokens(value: String): Set<String> = Normalizer.normalize(value.lowercase(), Normalizer.Form.NFD)
        .replace(Regex("\\p{M}"), "").replace(Regex("[^\\p{L}\\p{N} ]"), " ")
        .split(Regex("\\s+")).filter { it.length > 1 && it !in setOf("the", "feat", "ft", "official", "audio", "video") }.toSet()

    private fun match(track: Map<String, Any?>, id: String): String {
        val search = request("ytsearch5:${track["artist"]} ${track["title"]} audio")
        search.addOption("--flat-playlist")
        search.addOption("--dump-single-json")
        val results = JSONObject(YoutubeDL.getInstance().execute(search, id).out).optJSONArray("entries") ?: JSONArray()
        val titleTokens = tokens(track["title"] as String)
        val artistTokens = tokens(track["artist"] as String)
        val expected = (track["durationSeconds"] as? Number)?.toDouble() ?: 0.0
        var best: JSONObject? = null
        var bestScore = -1.0
        for (i in 0 until results.length()) {
            val candidate = results.optJSONObject(i) ?: continue
            val words = tokens(candidate.optString("title"))
            val by = tokens(candidate.optString("channel") + " " + candidate.optString("uploader") + " " + candidate.optString("title"))
            val titleScore = if (titleTokens.isEmpty()) 0.0 else titleTokens.intersect(words).size.toDouble() / titleTokens.size
            val artistScore = if (artistTokens.isEmpty()) 0.0 else artistTokens.intersect(by).size.toDouble() / artistTokens.size
            val duration = candidate.optDouble("duration", 0.0)
            val durationOk = expected == 0.0 || (duration > 0 && abs(duration - expected) <= maxOf(20.0, expected * .15))
            val score = titleScore * .7 + artistScore * .3
            if (titleScore >= .7 && artistScore >= .5 && durationOk && score > bestScore) {
                best = candidate; bestScore = score
            }
        }
        val videoId = best?.optString("id") ?: throw IllegalStateException("No se encontró una coincidencia suficientemente cercana en YouTube.")
        require(Regex("[A-Za-z0-9_-]{11}").matches(videoId))
        return "https://www.youtube.com/watch?v=$videoId"
    }

    private fun download(args: Map<String, Any?>): Map<String, Any> {
        val id = args["id"] as String
        checkCancelled(id)
        FFmpeg.getInstance().init(applicationContext)
        try {
            return downloader.download(args) { cancelled.contains(id) }
        } finally {
            cancelled.remove(id)
        }
    }

    private fun friendlyError(error: Exception): String {
        val message = error.message.orEmpty()
        return when {
            error is InterruptedException || message.contains("cancel", true) -> "Descarga cancelada."
            message.contains("private", true) || message.contains("sign in", true) || message.contains("not available", true) -> "Este contenido no está disponible públicamente."
            message.contains("429") -> "El servicio ha limitado las peticiones. Inténtalo más tarde."
            message.contains("confirm", true) || message.contains("bot", true) -> "YouTube ha bloqueado temporalmente la petición. Prueba más tarde o con otra conexión."
            message.contains("space", true) -> "No queda espacio suficiente en el dispositivo."
            error is IllegalStateException -> message.take(300)
            else -> "No se pudo obtener el audio. Revisa tu conexión o actualiza el motor desde Ajustes."
        }
    }
}
