package app.listlike.listlike

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock

/** Keeps the active download process alive and exposes its progress to Android. */
class DownloadForegroundService : Service() {
    private var wakeLock: PowerManager.WakeLock? = null
    companion object {
        private const val CHANNEL = "playlist_downloads"
        private const val NOTIFICATION = 2107
        private val main = Handler(Looper.getMainLooper())
        private var service: DownloadForegroundService? = null
        private var activeId: String? = null
        private var title: String = "Tu playlist"
        private var latest: Map<String, Any>? = null
        private var lastUpdate = 0L
        private var finishedBeforeStart: String? = null
        private var onTimeout: (() -> Unit)? = null
        private var onTogglePause: ((Boolean) -> Boolean)? = null
        private var paused = false

        fun begin(context: Context, id: String, playlist: String, cancel: () -> Unit, togglePause: (Boolean) -> Boolean) {
            check(Looper.myLooper() == Looper.getMainLooper())
            check(activeId == null) { "Ya hay una playlist descargándose en segundo plano." }
            activeId = id
            title = playlist
            latest = null
            paused = false
            lastUpdate = 0L
            finishedBeforeStart = null
            onTimeout = cancel
            onTogglePause = togglePause
            try {
                context.startForegroundService(Intent(context, DownloadForegroundService::class.java))
            } catch (error: Exception) {
                activeId = null
                onTimeout = null
                onTogglePause = null
                throw error
            }
        }

        fun progress(event: Map<String, Any>) {
            main.post {
                if (event["id"] != activeId) return@post
                latest = event
                val now = SystemClock.elapsedRealtime()
                if (now - lastUpdate >= 750) {
                    service?.showProgress()
                    lastUpdate = now
                }
            }
        }

        fun setPaused(id: String, value: Boolean) {
            main.post {
                if (id != activeId) return@post
                paused = value
                service?.showProgress()
            }
        }

        fun finish(id: String, message: String) {
            main.post {
                if (id != activeId) return@post
                val running = service
                if (running == null) {
                    finishedBeforeStart = message
                } else {
                    running.showFinished(message)
                }
            }
        }
    }

    override fun onCreate() {
        super.onCreate()
        val manager = getSystemService(NotificationManager::class.java)
        manager.createNotificationChannel(NotificationChannel(CHANNEL, "Descargas", NotificationManager.IMPORTANCE_LOW))
        service = this
        startForeground(NOTIFICATION, notification("Preparando descarga", null, true))
        wakeLock = (getSystemService(POWER_SERVICE) as PowerManager)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Listlike:playlist-download")
            .apply { acquire(6 * 60 * 60 * 1000L) }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        startForeground(NOTIFICATION, notification("Preparando descarga", null, true))
        if (intent?.action == "app.listlike.TOGGLE_PAUSE") {
            val target = !paused
            try {
                if (onTogglePause?.invoke(target) == true) paused = target
            } catch (_: Exception) { }
        }
        val finished = finishedBeforeStart
        if (finished != null) {
            finishedBeforeStart = null
            showFinished(finished)
        } else {
            showProgress()
        }
        return START_NOT_STICKY
    }

    private fun notification(text: String, percent: Int?, ongoing: Boolean): Notification {
        val intent = packageManager.getLaunchIntentForPackage(packageName)
            ?: Intent(this, MainActivity::class.java)
        val pending = PendingIntent.getActivity(this, 0, intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        return Notification.Builder(this, CHANNEL)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle(title)
            .setContentText(text)
            .setContentIntent(pending)
            .setOnlyAlertOnce(true)
            .setOngoing(ongoing)
            .setAutoCancel(!ongoing)
            .apply {
                if (ongoing) {
                    setProgress(100, percent ?: 0, percent == null)
                    val toggle = Intent(this@DownloadForegroundService, DownloadForegroundService::class.java)
                        .setAction("app.listlike.TOGGLE_PAUSE")
                    val action = PendingIntent.getService(this@DownloadForegroundService, 1, toggle,
                        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
                    addAction(if (paused) android.R.drawable.ic_media_play else android.R.drawable.ic_media_pause,
                        if (paused) "Reanudar" else "Pausar", action)
                }
            }
            .build()
    }

    private fun showProgress() {
        val event = latest
        val percent = (event?.get("progress") as? Number)?.toDouble()?.let {
            (it.coerceIn(0.0, 1.0) * 100).toInt()
        }
        val done = (event?.get("completed") as? Number)?.toInt() ?: 0
        val text = if (paused) "Pausada · $done canciones guardadas"
            else if (percent == null) "Preparando descarga" else "$percent % · $done canciones guardadas"
        getSystemService(NotificationManager::class.java).notify(NOTIFICATION, notification(text, percent, true))
    }

    private fun showFinished(message: String) {
        stopForeground(STOP_FOREGROUND_DETACH)
        getSystemService(NotificationManager::class.java).notify(NOTIFICATION, notification(message, null, false))
        activeId = null
        onTimeout = null
        onTogglePause = null
        stopSelf()
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        onTimeout?.invoke()
        showFinished("La descarga alcanzó el límite de tiempo de Android")
    }

    override fun onDestroy() {
        wakeLock?.let { if (it.isHeld) it.release() }
        wakeLock = null
        if (service === this) service = null
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
