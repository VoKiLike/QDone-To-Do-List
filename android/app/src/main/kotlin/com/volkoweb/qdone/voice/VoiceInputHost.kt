package com.volkoweb.qdone.voice

import android.Manifest
import android.app.Activity
import android.app.KeyguardManager
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

/** Main thread owns session identity; one worker owns all Rust handles.
 * A short-lived capture thread keeps up with the microphone while ASR decodes.
 * Neither audio nor transcripts leave RAM here. */
internal class VoiceInputHost(private val activity: Activity, messenger: BinaryMessenger) {
    companion object {
        const val REQUEST_MIC = 0x514D
        private val lease = VoiceSessionLease()
    }
    private val context = activity.applicationContext
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor { Thread(it, "QDone voice decoder") }
    private val methods = MethodChannel(messenger, "qdone/voice_input")
    private val events = EventChannel(messenger, "qdone/voice_input/events")
    private var sink: EventChannel.EventSink? = null
    private var current: Session? = null
    private var requestedFor: Session? = null
    private var resumed = false
    private var closed = false

    private class Session(val id: Long, val requestPermission: Boolean) {
        @Volatile var cancelled = false
        @Volatile var stopping = false
        @Volatile var producerDone = false
        @Volatile var failure: String? = null
        var waitingGrant = false
        var launched = false
        var recording = false // Main thread only.
        val lock = Any()
        var microphone: AudioRecord? = null // under lock; blocks on read outside lock
        val audio = ArrayBlockingQueue<FloatArray>(125) // at most 5 s; never drop speech silently
        val meterPending = AtomicBoolean(false)
        fun stopMic(discard: Boolean) {
            synchronized(lock) {
                if (discard) cancelled = true
                stopping = true
                try { microphone?.stop() } catch (_: IllegalStateException) {}
            }
        }
    }

    private fun unlocked() = context.getSystemService(KeyguardManager::class.java)?.isDeviceLocked != true
    private fun permitted() = activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED
    private fun available() = context.packageManager.hasSystemFeature(PackageManager.FEATURE_MICROPHONE) && VoiceNative.available
    private fun emit(s: Session, type: String, vararg fields: Pair<String, Any>) {
        if (closed || current !== s) return
        val map = mutableMapOf<String, Any>("id" to s.id, "type" to type)
        map.putAll(fields)
        sink?.success(map)
    }
    private fun state(s: Session, value: String) = emit(s, "state", "state" to value)
    private fun end(s: Session, code: String? = null) {
        // A permission request that did not start a worker owns no native handle.
        // A launched worker holds the process lease until its model is closed.
        if (!s.launched) lease.release(s)
        if (current !== s) return
        if (code != null) {
            emit(s, "error", "code" to code, "message" to when (code) {
                "permission_denied" -> "Нет доступа к микрофону."
                "permission_permanently_denied" -> "Разрешите микрофон в настройках QDone."
                "unavailable" -> "Голосовой ввод недоступен на этом устройстве."
                "decoder_overload" -> "Не успеваю распознавать речь. Попробуйте ещё раз."
                "model_unavailable" -> "Не удалось открыть встроенную модель."
                "decoder_failed" -> "Не удалось распознать речь."
                else -> "Не удалось запустить или продолжить запись."
            })
        }
        state(s, "idle")
        current = null
    }
    private fun cancel(s: Session) { s.stopMic(true); end(s) }
    init {
        events.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, channel: EventChannel.EventSink) {
                sink = channel
                current?.takeUnless { it.launched || it.waitingGrant }?.let(::begin)
            }
            override fun onCancel(arguments: Any?) { current?.let(::cancel); sink = null }
        })
        methods.setMethodCallHandler { call, result ->
            when (call.method) {
                "availability" -> result.success(available())
                "hasPermission" -> result.success(permitted())
                "start", "stop", "cancel" -> {
                    val id = call.argument<Number>("id")?.toLong()
                    if (id == null || id < 0) { result.error("invalid_session", "Invalid session ID", null); return@setMethodCallHandler }
                    if (call.method == "start") {
                        if (current != null || requestedFor != null) {
                            result.error("busy", "Диктовка уже открыта.", null); return@setMethodCallHandler
                        }
                        if (!resumed || !unlocked() || !available()) {
                            result.error("unavailable", "Голосовой ввод сейчас недоступен.", null); return@setMethodCallHandler
                        }
                        val s = Session(id, call.argument<Boolean>("requestPermission") != false)
                        if (!lease.acquire(s)) {
                            result.error("busy", "Предыдущая диктовка ещё завершается.", null)
                            return@setMethodCallHandler
                        }
                        current = s
                        if (sink != null) begin(s)
                        else main.postDelayed({
                            // Different Flutter channels may attach in either
                            // order on a cold engine. No permission request or
                            // recording until an actual event listener exists.
                            if (current === s && sink == null) end(s, "unavailable")
                        }, 5000L)
                    } else {
                        current?.takeIf { it.id == id }?.let { s ->
                            if (call.method == "cancel" || !s.recording) cancel(s)
                            else if (!s.stopping) { s.stopMic(false); state(s, "finalizing") }
                        }
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun begin(s: Session) {
        if (closed || current !== s || s.cancelled || s.launched || s.waitingGrant) return
        if (!resumed || !unlocked() || sink == null) { end(s, "unavailable"); return }
        state(s, "preparing")
        if (permitted()) launch(s)
        else if (s.requestPermission) {
            requestedFor = s
            s.waitingGrant = true
            try { activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), REQUEST_MIC) }
            catch (_: RuntimeException) { requestedFor = null; end(s, "permission_denied") }
        } else end(s, "permission_denied")
    }

    fun isIdle() = current == null && requestedFor == null

    fun onGrant(granted: Boolean) {
        val s = requestedFor ?: return
        requestedFor = null
        if (current !== s || s.cancelled) return
        if (!granted || !permitted()) {
            end(s, if (activity.shouldShowRequestPermissionRationale(Manifest.permission.RECORD_AUDIO))
                "permission_denied" else "permission_permanently_denied")
        } else if (resumed) launch(s)
        // Android may return the permission before onResume. Only the original,
        // uncancelled request can continue, and onStop invalidates it.
    }
    fun onResume() {
        resumed = true
        current?.takeIf { it.waitingGrant && requestedFor == null && permitted() }?.let(::launch)
    }
    fun onPause() {
        resumed = false
        current?.takeUnless { it.waitingGrant && !it.launched }?.let(::cancel)
    }
    fun onStop() { resumed = false; current?.let(::cancel) }
    fun dispose() {
        current?.let(::cancel); closed = true; requestedFor = null; sink = null
        methods.setMethodCallHandler(null); events.setStreamHandler(null)
        worker.shutdown()
    }
    private fun launch(s: Session) {
        if (s.launched || s.cancelled || !resumed || current !== s) return
        s.waitingGrant = false; s.launched = true
        worker.execute { decode(s) }
    }
    private fun postText(s: Session, text: VoiceText, final: Boolean) {
        val stable = text.committed; val tentative = text.partial
        main.post {
            if (!s.cancelled) emit(s, "text", "committed" to stable, "partial" to tentative, "final" to final)
        }
    }

    private fun capture(s: Session, record: AudioRecord) {
        val frame = ShortArray(640)
        try {
            var total = 0
            while (!s.stopping) {
                val n = record.read(frame, 0, frame.size, AudioRecord.READ_BLOCKING)
                if (n <= 0) {
                    if (!s.stopping) s.failure = "microphone_failed"
                    break
                }
                if (s.cancelled) break
                val x = FloatArray(n) { frame[it] / 32768f }
                if (!s.audio.offer(x)) { s.failure = "decoder_overload"; break }
                if (!s.stopping && s.meterPending.compareAndSet(false, true)) {
                    val m = VoiceMeter.measure(x, n)
                    main.post {
                        s.meterPending.set(false)
                        if (!s.stopping && !s.cancelled) emit(s, "audio", "level" to m.level, "bands" to m.bands, "wave" to m.wave)
                    }
                }
                total += n
                // Explicit upper bound for forgotten sessions. Final text returns to
                // the editor; ending capture does not submit the message.
                if (total >= 16000 * 180) {
                    s.stopMic(false)
                    main.post { if (!s.cancelled) state(s, "finalizing") }
                }
            }
        } catch (_: RuntimeException) {
            if (!s.stopping) s.failure = "microphone_failed"
        } finally {
            synchronized(s.lock) {
                runCatching { record.stop() }; record.release(); s.microphone = null
            }
            s.producerDone = true
        }
    }

    @Suppress("MissingPermission")
    private fun decode(s: Session) {
        var handle = 0L
        var reader: Thread? = null
        var error: String? = null
        var stage = "model_unavailable"
        try {
            if (s.cancelled) return
            val files = VoiceBundle.paths(context) { s.cancelled }
            if (s.cancelled) return
            handle = VoiceNative.open(files[0].absolutePath, files[1].absolutePath)
            check(handle != 0L)
            stage = "microphone_failed"
            // Creation, first start, and synchronous stop on lifecycle loss share one lock.
            synchronized(s.lock) {
                if (s.cancelled) return
                check(unlocked() && permitted())
                val minimum = AudioRecord.getMinBufferSize(16000, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
                check(minimum > 0)
                val record = AudioRecord(MediaRecorder.AudioSource.VOICE_RECOGNITION, 16000,
                    AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT, maxOf(8192, minimum))
                s.microphone = record
                check(record.state == AudioRecord.STATE_INITIALIZED)
                record.startRecording()
                check(record.recordingState == AudioRecord.RECORDSTATE_RECORDING)
                main.post { if (!s.cancelled && current === s) { s.recording = true; state(s, "recording") } }
                reader = Thread({ capture(s, record) }, "QDone voice capture").apply { start() }
            }
            stage = "decoder_failed"
            val text = VoiceText()
            while (!s.cancelled && s.failure == null) {
                val x = s.audio.poll(40, TimeUnit.MILLISECONDS)
                if (x != null) {
                    if (text.reduce(VoiceNative.push(handle, x, x.size), false)) postText(s, text, false)
                } else if (s.producerDone && s.audio.isEmpty()) break
            }
            if (!s.cancelled && s.failure == null) {
                text.reduce(VoiceNative.finish(handle), true)
                postText(s, text, true)
            }
            error = s.failure
        } catch (_: Exception) { error = stage }
          catch (_: LinkageError) { error = "model_unavailable" }
          catch (_: OutOfMemoryError) { error = "model_unavailable" }
        finally {
            try {
                s.stopMic(false)
                // AudioRecord.stop unblocks a pending read. No session or clip survives
                // teardown. New owners cannot acquire the lease while cleanup runs.
                if (reader != null) reader?.join()
                else synchronized(s.lock) { s.microphone?.release(); s.microphone = null }
                s.audio.clear()
            } finally {
                // In the event of a native close failure, fail closed: do not
                // grant a second owner while the previous handle could be alive.
                if (handle != 0L) VoiceNative.close(handle)
                lease.release(s)
                val terminal = error
                main.post { if (!s.cancelled) end(s, terminal) }
            }
        }
    }
}
