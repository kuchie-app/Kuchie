package app.kuchie.reader

import android.Manifest
import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.Uri
import android.os.Build
import android.os.IBinder
import android.util.Log
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import androidx.core.content.edit
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import kotlin.math.roundToInt

/**
 * The downloads' progress notification, and the service that keeps Kuchie running for them after
 * it leaves the screen. On Android 16 the notification is a live update: it stays in the status
 * bar and on the lock screen, as the Live Activity does on iPhone.
 */
class DownloadsBridge(private val activity: Activity) {

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, "kuchie/download_live_activity").setMethodCallHandler { call, result ->
            when (call.method) {
                "update" -> {
                    askOnce()
                    DownloadNotification.show(
                        activity,
                        DownloadNotification.State(
                            source = call.argument<String>("source") ?: "local",
                            progress = call.argument<Double>("progress"),
                            remaining = call.argument<Int>("remaining") ?: 0,
                        ),
                    )
                    result.success(null)
                }
                "end" -> {
                    DownloadNotification.clear(activity)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        val background = MethodChannel(messenger, "kuchie/background_downloads")
        background.setMethodCallHandler { call, result ->
            when (call.method) {
                "begin" -> result.success(begin())
                "end" -> {
                    DownloadService.stop(activity)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        DownloadService.onExpired = { background.invokeMethod("expired", null) }
    }

    fun dispose() {
        DownloadService.onExpired = null
    }

    /** Android 13 shows no notification unasked. The first download says what it is for. */
    private fun askOnce() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU || !activity.hasWindowFocus()) return
        if (NotificationManagerCompat.from(activity).areNotificationsEnabled()) return
        val asked = activity.getSharedPreferences("kuchie_downloads", Context.MODE_PRIVATE)
        if (asked.getBoolean("asked", false)) return
        asked.edit { putBoolean("asked", true) }
        activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), DownloadNotification.ID)
    }

    private fun begin(): Boolean = try {
        DownloadService.start(activity)
        true
    } catch (error: IllegalStateException) {
        // Android 12 refuses one started too long after Kuchie left the screen.
        Log.w("Kuchie", "Background downloads refused", error)
        false
    }
}

/** Keeps the process running while chapters download. The queue itself stays in Dart. */
class DownloadService : Service() {

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        ServiceCompat.startForeground(
            this,
            DownloadNotification.ID,
            DownloadNotification.build(this),
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC else 0,
        )
        starting = false
        if (!wanted) stopSelf()
        return START_NOT_STICKY
    }

    /** Android 15 allows six hours of this a day. */
    override fun onTimeout(startId: Int, fgsType: Int) {
        onExpired?.invoke()
        stopSelf()
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        // The queue went with the app; it resumes the next time Kuchie opens.
        DownloadNotification.clear(this)
        stopSelf()
    }

    override fun onDestroy() {
        // The app shows the same notification itself while it is open.
        ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_DETACH)
        if (DownloadNotification.isIdle) DownloadNotification.clear(this)
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    companion object {
        var onExpired: (() -> Unit)? = null
        private var starting = false
        private var wanted = false

        fun start(context: Context) {
            ContextCompat.startForegroundService(context, Intent(context, DownloadService::class.java))
            starting = true
            wanted = true
        }

        fun stop(context: Context) {
            wanted = false
            // Android ends the app when a service is stopped before it showed its notification;
            // one still starting stops itself.
            if (!starting) context.stopService(Intent(context, DownloadService::class.java))
        }
    }
}

object DownloadNotification {

    class State(val source: String, val progress: Double?, val remaining: Int)

    const val ID = 4201
    private const val CHANNEL = "kuchie_downloads"
    private const val STEPS = 1000

    private var state: State? = null
    val isIdle get() = state == null

    fun show(context: Context, next: State) {
        state = next
        val manager = NotificationManagerCompat.from(context)
        if (!manager.areNotificationsEnabled()) return
        try {
            manager.notify(ID, build(context))
        } catch (_: SecurityException) {
            // Notifications were turned off in between.
        }
    }

    fun clear(context: Context) {
        state = null
        NotificationManagerCompat.from(context).cancel(ID)
    }

    fun build(context: Context): Notification {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                CHANNEL,
                context.getString(R.string.downloads_channel),
                NotificationManager.IMPORTANCE_LOW,
            )
            context.getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
        }
        val now = state
        val source = now?.source ?: "local"
        val progress = now?.progress?.takeIf { it.isFinite() }?.coerceIn(0.0, 1.0)
        val builder = NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_kuchie)
            .setColor(ContextCompat.getColor(context, R.color.kuchie_accent))
            .setContentTitle(
                context.getString(if (source == "server") R.string.downloads_server else R.string.downloads_local),
            )
            .setContentIntent(open(context, source))
            .setCategory(NotificationCompat.CATEGORY_PROGRESS)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setRequestPromotedOngoing(true)
        if (now != null && now.remaining > 0) {
            builder.setContentText(
                context.resources.getQuantityString(R.plurals.downloads_remaining, now.remaining, now.remaining),
            )
        }
        val step = ((progress ?: 0.0) * STEPS).roundToInt()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.BAKLAVA) {
            builder.setStyle(
                NotificationCompat.ProgressStyle()
                    .setProgressSegments(listOf(NotificationCompat.ProgressStyle.Segment(STEPS)))
                    .setProgress(step)
                    .setProgressIndeterminate(progress == null),
            )
            progress?.let { builder.setShortCriticalText("${(it * 100).roundToInt()}%") }
        } else {
            builder.setProgress(STEPS, step, progress == null)
        }
        return builder.build()
    }

    private fun open(context: Context, source: String): PendingIntent = PendingIntent.getActivity(
        context,
        0,
        Intent(Intent.ACTION_VIEW, Uri.parse("kuchie://downloads?tab=$source"), context, MainActivity::class.java),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )
}
