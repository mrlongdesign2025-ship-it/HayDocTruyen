package io.reader.truyen_reader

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

/** Giữ app chạy khi đang tải truyện mà tắt màn hình hoặc chuyển app khác. */
class DownloadService : Service() {
    companion object {
        private const val CHANNEL = "tai_truyen"
        private const val ID = 7301
        private var live: DownloadService? = null
        private var last = Info("Đang tải truyện", "", 0, 0)

        private class Info(val title: String, val text: String, val done: Int, val total: Int)

        /** false khi hệ điều hành không cho chạy nền lúc này; việc tải vẫn tiếp tục khi app đang mở. */
        fun show(c: Context, title: String, text: String, done: Int, total: Int): Boolean {
            last = Info(title, text, done, total)
            live?.let {
                it.manager.notify(ID, it.build())
                return true
            }
            return try {
                val i = Intent(c, DownloadService::class.java)
                if (Build.VERSION.SDK_INT >= 26) c.startForegroundService(i) else c.startService(i)
                true
            } catch (_: RuntimeException) {
                false
            }
        }

        fun hide(c: Context) {
            c.stopService(Intent(c, DownloadService::class.java))
        }
    }

    private val manager get() = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    private var lock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(NotificationChannel(CHANNEL, "Tải truyện", NotificationManager.IMPORTANCE_LOW))
        }
        try {
            if (Build.VERSION.SDK_INT >= 29) {
                startForeground(ID, build(), ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
            } else {
                startForeground(ID, build())
            }
        } catch (_: RuntimeException) {
            stopSelf()
            return START_NOT_STICKY
        }
        live = this
        if (lock == null) {
            lock = (getSystemService(Context.POWER_SERVICE) as PowerManager)
                .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "haydoctruyen:tai")
                .apply { acquire(6 * 60 * 60 * 1000L) }
        }
        return START_NOT_STICKY
    }

    private fun build(): Notification {
        val open = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        @Suppress("DEPRECATION")
        val b = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, CHANNEL) else Notification.Builder(this)
        return b.setSmallIcon(R.drawable.ic_stat_book)
            .setContentTitle(last.title)
            .setContentText(last.text)
            .setProgress(last.total, last.done, last.total == 0)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(open)
            .build()
    }

    /** Android 15 giới hạn mỗi ngày 6 giờ tải nền; hết giờ thì phải tự dừng dịch vụ. */
    override fun onTimeout(startId: Int, fgsType: Int) {
        stopSelf()
    }

    override fun onDestroy() {
        live = null
        lock?.let { if (it.isHeld) it.release() }
        lock = null
        super.onDestroy()
    }
}
