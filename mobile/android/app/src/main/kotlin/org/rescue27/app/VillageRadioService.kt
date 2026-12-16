package org.rescue27.app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import java.lang.ref.WeakReference

/**
 * One user-started, non-sticky radio session. The Flutter engine and Bluetooth
 * endpoints live in the same process. Losing that session stops this service.
 * No alarm, reboot receiver, wake lock or exemption from power management.
 */
class VillageRadioService : Service() {
    companion object {
        const val START = "org.rescue27.app.radio.BEGIN"
        const val STOP = "org.rescue27.app.radio.END"
        private const val CHANNEL = "rescue27.network"
        private const val NOTICE = 2727
        var owner: WeakReference<MainActivity>? = null

        fun notificationsAvailable(context: Context): Boolean {
            val manager = context.getSystemService(NotificationManager::class.java) ?: return false
            val channel = NotificationChannel(CHANNEL, "Lokales Funknetz", NotificationManager.IMPORTANCE_LOW)
            channel.description = "Zeigt die von dir gestartete Netzverbindung an."
            channel.setSound(null, null)
            channel.enableVibration(false)
            channel.enableLights(false)
            channel.setShowBadge(false)
            manager.createNotificationChannel(channel)
            return manager.areNotificationsEnabled() &&
                manager.getNotificationChannel(CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE
        }
    }

    private val handler = Handler(Looper.getMainLooper())
    private var running = false
    private var session: WeakReference<MainActivity>? = null
    private val maintain = object : Runnable {
        override fun run() {
            if (!running) return
            val activity = session?.get()
            if (activity == null || !activity.networkSessionAlive()) {
                finish("Hintergrundbetrieb beendet.")
                return
            }
            if (!runCatching { notificationsAvailable(this@VillageRadioService) }.getOrDefault(false)) {
                finish("Mitteilungen deaktiviert. Hintergrundbetrieb beendet.")
                return
            }
            // Ask the already authenticated radio session to process queued
            // hand-offs and power limits while the screen is off.
            activity.backgroundExchange()
            handler.postDelayed(this, 15000L)
        }
    }

    private fun notification(): Notification {
        val reopen = PendingIntent.getActivity(this, 0,
            Intent(this, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val stop = PendingIntent.getService(this, 1,
            Intent(this, VillageRadioService::class.java).setAction(STOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val builder = Notification.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_radio)
            .setContentTitle("RESCUE27-Netz aktiv")
            .setContentText("Lokaler Funk im Hintergrund")
            .setCategory(Notification.CATEGORY_SERVICE)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setOnlyAlertOnce(true)
            .setOngoing(true)
            .setShowWhen(false)
            .setContentIntent(reopen)
            .setDeleteIntent(stop)
            .addAction(Notification.Action.Builder(null, "Hintergrund aus", stop).build())
        if (Build.VERSION.SDK_INT >= 31) {
            builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }
        return builder.build()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action != START) {
            finish("Hintergrundbetrieb aus.")
            return START_NOT_STICKY
        }
        session = owner
        val activity = session?.get()
        if (activity == null || !activity.canPromoteRadio()) {
            finish("Zum Starten die App öffnen.")
            return START_NOT_STICKY
        }
        try {
            if (!notificationsAvailable(this)) {
                finish("Mitteilungen sind gesperrt. Hintergrundbetrieb bleibt aus.")
                return START_NOT_STICKY
            }
            if (Build.VERSION.SDK_INT >= 29) {
                startForeground(NOTICE, notification(), ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
            } else {
                startForeground(NOTICE, notification())
            }
            running = true
            activity.backgroundChanged(true, "Hintergrundbetrieb aktiv. Android kann den Funk einschränken.")
            handler.removeCallbacks(maintain)
            handler.postDelayed(maintain, 15000L)
        } catch (_: RuntimeException) {
            finish("Android hat den Hintergrundbetrieb nicht zugelassen.")
        }
        return START_NOT_STICKY
    }

    private fun finish(message: String) {
        running = false
        handler.removeCallbacks(maintain)
        val activity = if (owner === session) session?.get() else null
        session = null
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
        activity?.backgroundChanged(false, message)
    }

    override fun onDestroy() {
        handler.removeCallbacks(maintain)
        if (running && owner === session) session?.get()?.backgroundChanged(false, "Hintergrundbetrieb beendet.")
        running = false
        session = null
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
