@file:Suppress("DEPRECATION")
package org.rescue27.app

import android.Manifest.permission.RECORD_AUDIO
import android.annotation.SuppressLint
import android.media.*
import android.media.audiofx.AcousticEchoCanceler
import android.os.Build
import android.os.Process
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.ArrayBlockingQueue
import kotlin.concurrent.thread

/** Full duplex speech, with no files and no background recording service. */
internal class CallAudioBridge(
    activity: MainActivity, messenger: BinaryMessenger, mayPrompt: () -> Boolean
) : CallCapture(activity, messenger, "audio", RECORD_AUDIO, REQUEST, "Mikrofon", mayPrompt) {
    companion object {
        const val REQUEST = 2730
        private const val RATE = 8000
        private const val BYTES = RATE * 40 / 1000 * 2
        private const val PCM = AudioFormat.ENCODING_PCM_16BIT
    }

    private val manager by lazy { activity.getSystemService(AudioManager::class.java)!! }
    private var focus: AudioFocusRequest? = null
    private var previousMode: Int? = null
    private var previousSpeaker = false
    private var speaker = false
    private var input: AudioRecord? = null
    private var output: AudioTrack? = null
    private var echo: AcousticEchoCanceler? = null
    private var playback: Thread? = null
    private var recording: Thread? = null
    private var queue: ArrayBlockingQueue<ByteArray>? = null
    @Volatile private var muted = false
    @Volatile private var muteGeneration = 0L

    override fun reset() {
        muted = false
        speaker = false
        muteGeneration++
    }

    @SuppressLint("MissingPermission")
    override fun open(run: Run) {
        val attributes = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_VOICE_COMMUNICATION)
            .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
            .build()
        if (manager.mode == AudioManager.MODE_IN_CALL || manager.isMicrophoneMute) {
            fail("microphone", "Mikrofon belegt oder vom System gesperrt.")
            return
        }
        val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
            .setAudioAttributes(attributes)
            .setOnAudioFocusChangeListener({ change ->
                if (change < 0 && run.active) fail("focus", "Android hat den Anruf unterbrochen.")
            }, main)
            .build()
        if (manager.requestAudioFocus(request) != AudioManager.AUDIOFOCUS_REQUEST_GRANTED) {
            fail("focus", "Ton ist durch eine andere Anwendung belegt.")
            return
        }
        focus = request
        previousMode = manager.mode
        previousSpeaker = manager.isSpeakerphoneOn
        manager.mode = AudioManager.MODE_IN_COMMUNICATION
        route(speaker)

        val recordBuffer = AudioRecord.getMinBufferSize(RATE, AudioFormat.CHANNEL_IN_MONO, PCM)
        val playBuffer = AudioTrack.getMinBufferSize(RATE, AudioFormat.CHANNEL_OUT_MONO, PCM)
        check(recordBuffer > 0 && playBuffer > 0)
        val record = AudioRecord.Builder()
            .setAudioSource(MediaRecorder.AudioSource.VOICE_COMMUNICATION)
            .setAudioFormat(format(AudioFormat.CHANNEL_IN_MONO))
            .setBufferSizeInBytes(maxOf(recordBuffer, BYTES * 3))
            .build()
        input = record
        check(record.state == AudioRecord.STATE_INITIALIZED)
        runCatching {
            if (AcousticEchoCanceler.isAvailable()) {
                echo = AcousticEchoCanceler.create(record.audioSessionId)
                echo?.enabled = true
            }
        }
        val track = AudioTrack.Builder()
            .setAudioAttributes(attributes)
            .setAudioFormat(format(AudioFormat.CHANNEL_OUT_MONO))
            .setTransferMode(AudioTrack.MODE_STREAM)
            .setBufferSizeInBytes(maxOf(playBuffer, BYTES * 2))
            .build()
        output = track
        check(track.state == AudioTrack.STATE_INITIALIZED)
        track.play()
        record.startRecording()
        check(record.recordingState == AudioRecord.RECORDSTATE_RECORDING)

        val incoming = ArrayBlockingQueue<ByteArray>(3)
        queue = incoming
        playback = thread(name = "rescue27-call-output", isDaemon = true) {
            try {
                Process.setThreadPriority(Process.THREAD_PRIORITY_AUDIO)
                while (run.active) {
                    val bytes = incoming.take()
                    var offset = 0
                    while (run.active && offset < BYTES) {
                        val count = track.write(bytes, offset, BYTES - offset, AudioTrack.WRITE_BLOCKING)
                        check(count > 0)
                        offset += count
                    }
                }
            } catch (_: Exception) {
                if (run.active) run.error("playback", "Tonwiedergabe unterbrochen.")
            }
        }
        recording = thread(name = "rescue27-call-input", isDaemon = true) {
            try {
                Process.setThreadPriority(Process.THREAD_PRIORITY_AUDIO)
                var n = 0
                while (run.active) {
                    val epoch = muteGeneration
                    val bytes = ByteArray(BYTES)
                    var offset = 0
                    while (run.active && offset < BYTES) {
                        val count = record.read(bytes, offset, BYTES - offset, AudioRecord.READ_BLOCKING)
                        check(count > 0)
                        offset += count
                    }
                    if (!run.active) break
                    if (n++ % 8 == 0 && (manager.isMicrophoneMute ||
                            (Build.VERSION.SDK_INT >= 29 &&
                                record.activeRecordingConfiguration?.isClientSilenced == true))) {
                        run.error("microphone", "Android hat den Mikrofonzugriff gesperrt.")
                        break
                    }
                    if (muted || epoch != muteGeneration) bytes.fill(0)
                    run.offer(bytes) { !muted && epoch == muteGeneration }
                }
            } catch (_: Exception) {
                if (run.active) run.error("microphone", "Das Mikrofon liefert keinen Ton mehr.")
            }
        }
    }

    private fun format(mask: Int) = AudioFormat.Builder()
        .setSampleRate(RATE).setEncoding(PCM).setChannelMask(mask).build()

    private fun route(enabled: Boolean) {
        if (Build.VERSION.SDK_INT >= 31) {
            if (!enabled) {
                // In communication mode Android defaults to a connected
                // headset, otherwise to the earpiece where available.
                manager.clearCommunicationDevice()
            } else {
                val target = manager.availableCommunicationDevices.firstOrNull {
                    it.type == AudioDeviceInfo.TYPE_BUILTIN_SPEAKER
                }
                check(target != null && manager.setCommunicationDevice(target))
            }
        } else {
            manager.isSpeakerphoneOn = enabled
        }
    }

    override fun command(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "mute" -> {
                muted = call.argument<Boolean>("enabled") == true
                muteGeneration++
            }
            "speaker" -> {
                val requested = call.argument<Boolean>("enabled") == true
                if (previousMode != null) route(requested)
                speaker = requested
            }
            "play" -> {
                val bytes = call.argument<ByteArray>("bytes")
                val target = queue
                if (bytes?.size == BYTES && target != null && !target.offer(bytes)) {
                    target.poll()
                    target.offer(bytes)
                }
            }
            else -> return result.notImplemented()
        }
        result.success(null)
    }

    override fun close() {
        val record = input
        val track = output
        input = null
        output = null
        queue?.clear()
        queue = null
        recording?.interrupt()
        playback?.interrupt()
        recording = null
        playback = null
        runCatching { record?.stop() }
        runCatching { track?.pause() }
        runCatching { track?.flush() }
        runCatching { echo?.release() }
        echo = null
        runCatching { record?.release() }
        runCatching { track?.release() }
        previousMode?.let { mode ->
            runCatching {
                if (Build.VERSION.SDK_INT >= 31) manager.clearCommunicationDevice()
                else manager.isSpeakerphoneOn = previousSpeaker
            }
            runCatching { manager.mode = mode }
        }
        previousMode = null
        focus?.let { runCatching { manager.abandonAudioFocusRequest(it) } }
        focus = null
    }
}
