package org.rescue27.app

import android.content.pm.PackageManager
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.atomic.AtomicBoolean

/** Media is strictly bound to a visible, resumed Activity. Requests and
 * callbacks carry a per-call ID, plus a local generation for native restarts. */
internal abstract class CallCapture(
    protected val activity: MainActivity,
    messenger: BinaryMessenger,
    name: String,
    private val permission: String,
    private val requestCode: Int,
    private val label: String,
    private val mayPrompt: () -> Boolean
) {
    private val channel = MethodChannel(messenger, "org.rescue27.app/call_$name")
    protected val main = Handler(Looper.getMainLooper())
    private var session: Long? = null
    private var opening: MethodChannel.Result? = null
    private var resumed = false
    private var launched = false
    private var firstFrame = false
    var asking = false
        private set
    @Volatile private var generation = 0L
    private val deadline = Runnable {
        if (launched && !firstFrame) fail("unavailable", "$label liefert keine Daten.")
    }

    init {
        channel.setMethodCallHandler { call, result ->
            val id = call.argument<Number>("session")?.toLong()
            when {
                id == null -> result.error("session", "Gespräch fehlt.", null)
                call.method == "start" -> begin(id, result)
                session != id -> result.success(null) // stale close/play
                call.method == "stop" -> {
                    finish("cancelled", "Freigabe beendet.", false)
                    result.success(null)
                }
                else -> try {
                    command(call, result)
                } catch (_: Exception) {
                    result.error("device", "Geräteeinstellung nicht möglich.", null)
                }
            }
        }
    }

    private fun permitted() =
        activity.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    private fun begin(id: Long, result: MethodChannel.Result) {
        if (!resumed || !activity.userVisible()) {
            result.error("background", "Öffne die App, um das Gespräch zu starten.", null)
            return
        }
        if (session != null || asking || !mayPrompt()) {
            result.error("busy", "Schließe zuerst die laufende Freigabe ab.", null)
            return
        }
        session = id
        opening = result
        reset()
        if (permitted()) {
            launch()
        } else {
            asking = true
            try {
                activity.requestPermissions(arrayOf(permission), requestCode)
            } catch (_: Exception) {
                asking = false
                fail("permission", "Keine Freigabe für $label möglich.")
            }
        }
    }

    fun permissionResult(granted: Boolean) {
        if (!asking) return
        asking = false
        if (session == null) return
        if (!granted || !permitted()) {
            fail("permission", "$label nicht freigegeben. Prüfe die App-Berechtigungen.")
        } else if (resumed) {
            launch()
        }
    }

    fun resume() {
        resumed = true
        if (!asking && session != null && !launched) launch()
    }

    fun pause(ownPermissionDialog: Boolean) {
        resumed = false
        // Android pauses the Activity for its runtime dialog. Release the
        // hardware even then, and resume only this exact, still visible call.
        if (ownPermissionDialog) suspendHardware() else stop()
    }

    fun stop() = fail("background", "$label beendet. Die App ist nicht mehr im Vordergrund.")

    fun dispose() {
        stop()
        channel.setMethodCallHandler(null)
    }

    private fun launch() {
        if (launched || session == null || !resumed || asking) return
        if (!activity.userVisible() || !permitted()) {
            fail("permission", "$label ist nicht freigegeben.")
            return
        }
        launched = true
        firstFrame = false
        val run = Run(++generation)
        main.postDelayed(deadline, 8000)
        try {
            open(run)
        } catch (_: SecurityException) {
            fail("permission", "Der Zugriff auf $label ist gesperrt.")
        } catch (_: Exception) {
            fail("unavailable", "$label ist belegt oder nicht verfügbar.")
        }
    }

    protected inner class Run(private val number: Long) {
        val active get() = generation == number
        private val inFlight = AtomicBoolean()

        fun error(code: String, message: String) {
            main.post { if (active) fail(code, message) }
        }

        // At most one frame can be queued in Android's main looper or the
        // Flutter messenger. A slow consumer drops media instead of adding lag.
        fun offer(bytes: ByteArray, allowed: () -> Boolean = { true }) {
            if (!active || !inFlight.compareAndSet(false, true)) return
            main.post {
                if (!active || !resumed) {
                    inFlight.set(false)
                    return@post
                }
                if (!firstFrame) {
                    firstFrame = true
                    main.removeCallbacks(deadline)
                    val result = opening
                    opening = null
                    result?.success(null)
                }
                if (!allowed()) {
                    inFlight.set(false)
                    return@post
                }
                val ack = object : MethodChannel.Result {
                    override fun success(result: Any?) { inFlight.set(false) }
                    override fun error(code: String, message: String?, details: Any?) {
                        inFlight.set(false)
                        if (active) fail("channel", "Übertragung fehlgeschlagen.")
                    }
                    override fun notImplemented() {
                        inFlight.set(false)
                        if (active) finish("cancelled", "Freigabe beendet.", false)
                    }
                }
                channel.invokeMethod("frame", mapOf("session" to session, "bytes" to bytes), ack)
            }
        }
    }

    private fun suspendHardware() {
        if (!launched) return
        launched = false
        generation++
        main.removeCallbacks(deadline)
        close()
    }

    protected fun fail(code: String, message: String) = finish(code, message, true)

    private fun finish(code: String, message: String, notify: Boolean) {
        val id = session ?: return
        session = null
        suspendHardware()
        val result = opening
        opening = null
        if (result != null) {
            result.error(code, message, null)
        } else if (notify) {
            channel.invokeMethod("interrupted", mapOf(
                "session" to id, "code" to code, "message" to message
            ))
        }
    }

    protected open fun reset() {}
    protected abstract fun open(run: Run)
    protected abstract fun close()
    protected open fun command(call: MethodCall, result: MethodChannel.Result) = result.notImplemented()
}
