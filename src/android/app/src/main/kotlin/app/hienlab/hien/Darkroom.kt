package app.hienlab.hien

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.os.PowerManager

/** Keeps the app alive, with a visible notice, while a video is being made and the person looks at something else. */
class Darkroom : Service() {
    private var awake: PowerManager.WakeLock? = null

    override fun onBind(i: Intent?): IBinder? = null

    override fun onStartCommand(i: Intent?, flags: Int, id: Int): Int {
        val n = notice(this, i?.getStringExtra("title") ?: "", 0)
        try { when {
            Build.VERSION.SDK_INT >= 35 -> startForeground(ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROCESSING)
            Build.VERSION.SDK_INT >= 29 -> startForeground(ID, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
            else -> startForeground(ID, n)
        } } catch (_: Exception) { wanted = false; stopSelf(id); return START_NOT_STICKY } // Refused, for instance when today's hours are used up.
        running = true
        // With the screen off the processor would doze and the video stand still.
        if (awake == null) awake = getSystemService(PowerManager::class.java).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "hien:darkroom").apply { setReferenceCounted(false); acquire(3 * 60 * 60 * 1000L) }
        if (!wanted) stopSelf(id)
        return START_NOT_STICKY
    }

    /** Android allows only so many hours a day; when they run out the video goes on only while the app is open. */
    override fun onTimeout(startId: Int, type: Int) = stopSelf(startId)

    override fun onTaskRemoved(i: Intent?) = stopSelf()

    override fun onDestroy() { running = false; awake?.let { if (it.isHeld) it.release() }; awake = null; super.onDestroy() }

    companion object {
        private const val ID = 7
        private const val CHANNEL = "darkroom"

        // Android kills an app whose service is stopped before it has shown its notice, so an early stop waits for that.
        @Volatile private var wanted = false
        @Volatile private var running = false

        fun notice(c: Context, title: String, done: Int): Notification {
            val m = c.getSystemService(NotificationManager::class.java)
            val b = if (Build.VERSION.SDK_INT >= 26) {
                m.createNotificationChannel(NotificationChannel(CHANNEL, title, NotificationManager.IMPORTANCE_LOW))
                Notification.Builder(c, CHANNEL)
            } else @Suppress("DEPRECATION") Notification.Builder(c)
            val open = PendingIntent.getActivity(c, 0, Intent(c, MainActivity::class.java).setAction(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            return b.setSmallIcon(R.drawable.ic_notice).setContentTitle(title).setProgress(100, done, false).setOngoing(true).setOnlyAlertOnce(true).setContentIntent(open).build()
        }

        fun start(c: Context, title: String): Boolean = try {
            val i = Intent(c, Darkroom::class.java).putExtra("title", title)
            if (Build.VERSION.SDK_INT >= 26) c.startForegroundService(i) else c.startService(i)
            wanted = true
            true
        } catch (_: Exception) { false } // Not allowed right now: the video is still made while the app is open.

        fun step(c: Context, title: String, done: Int) { if (running && wanted) c.getSystemService(NotificationManager::class.java).notify(ID, notice(c, title, done)) }

        fun stop(c: Context) { wanted = false; if (running) c.stopService(Intent(c, Darkroom::class.java)); c.getSystemService(NotificationManager::class.java).cancel(ID) }
    }
}
