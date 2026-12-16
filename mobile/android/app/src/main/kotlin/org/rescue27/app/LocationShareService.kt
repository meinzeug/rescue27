package org.rescue27.app

import android.Manifest.permission.*
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.location.LocationManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference

/** Session-bound visibility and permission checks, independent of the radio. */
internal class LocationShareBridge(
    private val activity: MainActivity,
    messenger: BinaryMessenger,
    private val canAsk: () -> Boolean
) {
    companion object { const val REQUEST = 2729 }
    private val channel = MethodChannel(messenger, "org.rescue27.app/location")
    private val handler = Handler(Looper.getMainLooper())
    private var request: MethodChannel.Result? = null
    val pending get() = request != null
    private var active = false
    private val deadline = Runnable { if (pending) stop() }

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    if (!activity.userVisible() || pending || !canAsk()) {
                        result.success(false)
                    } else if (active) {
                        result.success(LocationShareService.allowed(activity))
                    } else {
                        request = result
                        if (Build.VERSION.SDK_INT >= 33 &&
                            activity.checkSelfPermission(POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                            runCatching { activity.requestPermissions(arrayOf(POST_NOTIFICATIONS), REQUEST) }
                                .onFailure { stop() }
                        } else permissionResult()
                    }
                }
                "stop" -> { stop(); result.success(null) }
                "status" -> result.success(active && LocationShareService.allowed(activity))
                else -> result.notImplemented()
            }
        }
    }

    fun canStart() = pending && activity.userVisible() && LocationShareService.allowed(activity)

    fun permissionResult() {
        if (!pending) return
        if (!canStart()) { stop(); return }
        LocationShareService.owner = WeakReference(this)
        handler.postDelayed(deadline, 8000L)
        runCatching {
            activity.startForegroundService(Intent(activity, LocationShareService::class.java)
                .setAction(LocationShareService.START))
        }.onFailure { stop() }
    }

    fun state(enabled: Boolean) {
        handler.removeCallbacks(deadline)
        val change = active && !enabled
        active = enabled
        val result = request
        request = null
        result?.success(enabled)
        if (change) channel.invokeMethod("stopped", null)
    }

    fun pulse(): Boolean {
        if (!active || activity.isFinishing || activity.isDestroyed) return false
        channel.invokeMethod("tick", null)
        return true
    }

    private fun stop() {
        if (LocationShareService.owner?.get() === this) {
            LocationShareService.owner = null
            runCatching { activity.stopService(Intent(activity, LocationShareService::class.java)) }
        }
        active = false
        state(false)
    }

    fun dispose() { stop(); channel.setMethodCallHandler(null) }
}

/** No GPS history, wake locks, boot receiver, background launch or automatic restart. */
class LocationShareService : Service() {
    companion object {
        const val START = "org.rescue27.app.location.BEGIN"
        private const val STOP = "org.rescue27.app.location.END"
        private const val CHANNEL = "rescue27.location"
        private const val NOTICE = 2729
        internal var owner: WeakReference<LocationShareBridge>? = null

        fun allowed(context: Context): Boolean = runCatching {
            val manager = context.getSystemService(NotificationManager::class.java)!!
            val location = context.getSystemService(LocationManager::class.java)!!
            val serviceEnabled = if (Build.VERSION.SDK_INT >= 28) location.isLocationEnabled
                else location.isProviderEnabled(LocationManager.GPS_PROVIDER) ||
                     location.isProviderEnabled(LocationManager.NETWORK_PROVIDER)
            fun granted(name: String) = context.checkSelfPermission(name) == PackageManager.PERMISSION_GRANTED
            val channel = NotificationChannel(CHANNEL, "Standortfreigabe", NotificationManager.IMPORTANCE_LOW)
            channel.setSound(null, null)
            channel.enableVibration(false)
            channel.setShowBadge(false)
            manager.createNotificationChannel(channel)
            serviceEnabled && (granted(ACCESS_COARSE_LOCATION) || granted(ACCESS_FINE_LOCATION)) &&
                (Build.VERSION.SDK_INT < 33 || granted(POST_NOTIFICATIONS)) &&
                manager.areNotificationsEnabled() &&
                manager.getNotificationChannel(CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE
        }.getOrDefault(false)
    }

    private val handler = Handler(Looper.getMainLooper())
    private var session: WeakReference<LocationShareBridge>? = null
    private val pulse = object : Runnable {
        override fun run() {
            if (owner !== session || !allowed(this@LocationShareService) || session?.get()?.pulse() != true) {
                finish()
                return
            }
            handler.postDelayed(this, 45000L)
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action != START) { finish(); return START_NOT_STICKY }
        session = owner
        val bridge = session?.get()
        if (bridge == null || !bridge.canStart()) { finish(); return START_NOT_STICKY }
        try {
            val flagsPI = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            val reopen = PendingIntent.getActivity(this, NOTICE,
                Intent(this, MainActivity::class.java)
                    .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP), flagsPI)
            val stop = PendingIntent.getService(this, NOTICE,
                Intent(this, LocationShareService::class.java).setAction(STOP), flagsPI)
            val builder = Notification.Builder(this, CHANNEL)
                .setSmallIcon(R.drawable.ic_radio)
                .setContentTitle("RESCUE27-Standortfreigabe aktiv")
                .setContentText("Regelmäßige Messungen im Hintergrund")
                .setCategory(Notification.CATEGORY_SERVICE)
                .setVisibility(Notification.VISIBILITY_PUBLIC)
                .setOnlyAlertOnce(true).setOngoing(true).setShowWhen(false)
                .setContentIntent(reopen).setDeleteIntent(stop)
                .addAction(Notification.Action.Builder(null, "Freigabe stoppen", stop).build())
            if (Build.VERSION.SDK_INT >= 31) {
                builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
            }
            if (Build.VERSION.SDK_INT >= 29) {
                startForeground(NOTICE, builder.build(), ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION)
            } else startForeground(NOTICE, builder.build())
            bridge.state(true)
            handler.removeCallbacks(pulse)
            handler.postDelayed(pulse, 45000L)
        } catch (_: RuntimeException) { finish() }
        return START_NOT_STICKY
    }

    private fun release() {
        handler.removeCallbacks(pulse)
        if (owner === session) {
            owner = null
            session?.get()?.state(false)
        }
        session = null
    }

    private fun finish() {
        release()
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onDestroy() { release(); super.onDestroy() }
    override fun onBind(intent: Intent?): IBinder? = null
}
