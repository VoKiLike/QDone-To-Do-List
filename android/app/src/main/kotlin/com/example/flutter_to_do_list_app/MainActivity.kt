package com.volkoweb.qdone

import android.Manifest
import android.content.pm.PackageManager
import android.content.res.Configuration
import com.volkoweb.qdone.voice.VoiceInputHost
import com.volkoweb.qdone.voice.VoiceNative
import com.volkoweb.qdone.voice.VoiceWidgetActivity
import com.volkoweb.qdone.voice.VoiceWidgetHandoff
import android.app.Activity
import android.app.ActivityManager.TaskDescription
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.os.Build
import android.util.Log
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var voiceInput: VoiceInputHost? = null
    private var voiceWidgetBridge: MethodChannel? = null
    private var widgetPermissionResult: MethodChannel.Result? = null
    private var voiceMainResumed = false
    private var handoffReady = false
    private var launcherIdentity: QDoneLauncherIcon? = null
    private val recents = RecentsIdentity<TaskDescription>(
        copy = { TaskDescription(it) },
        decorate = { key, source ->
            runCatching { launcherIdentity?.recentsDescription(key, source) }
                .onFailure { Log.w("QDoneIdentity", "Task icon unavailable on this launcher", it) }
                .getOrNull()
        },
        publish = { description ->
            // A finishing activity or an OEM task manager can reject a card update. It should
            // never interrupt the launcher selection, widget redraw, or Flutter navigation.
            runCatching { super.setTaskDescription(description) }
                .onFailure { Log.w("QDoneIdentity", "Recents refresh deferred", it) }
        }
    )
    private fun reflectChoice(key: String) {
        val switched = recents.select(key)
        if (switched) runCatching {
            // Let the provider rebuild from its existing local snapshot. No Flutter/SQLite sync.
            refreshWidgetArtwork()
        }.onFailure { Log.w("QDoneIdentity", "Widget art refresh deferred", it) }
    }

    private fun refreshWidgetArtwork() {
        val manager = AppWidgetManager.getInstance(this)
        for (type in listOf(QDoneWidgetProvider::class.java, QDoneVoiceWidgetProvider::class.java)) {
            val component = ComponentName(this, type)
            val ids = manager.getAppWidgetIds(component)
            if (ids.isNotEmpty()) sendBroadcast(Intent(AppWidgetManager.ACTION_APPWIDGET_UPDATE)
                .setComponent(component).putExtra(AppWidgetManager.EXTRA_APPWIDGET_IDS, ids))
        }
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        runCatching { refreshWidgetArtwork() }
    }

    private fun claimVoiceHandoff(source: Intent?): Boolean {
        if (source?.action != VoiceWidgetHandoff.ACTION ||
            source.data != Uri.parse("qdone://assistant") ||
            source.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return false
        // Only a live, one-shot nonce created inside VoiceWidgetActivity is
        // trusted. External launcher intents can open a page but never send it text.
        val claimed = runCatching {
            VoiceWidgetHandoff.shared.claim(source.getStringExtra(VoiceWidgetHandoff.EXTRA_TOKEN))
        }.getOrDefault(false)
        source.removeExtra(VoiceWidgetHandoff.EXTRA_TOKEN)
        if (claimed) handoffReady = true
        return claimed
    }

    private fun notifyVoiceHandoff() {
        if (handoffReady && voiceMainResumed) voiceWidgetBridge?.invokeMethod("onHandoff", null)
    }

    /** Flutter's Title widget writes an iconless TaskDescription after route and theme changes.
     * Decorate every such write, not just resume/pause. A delayed framework message must use the
     * currently enabled alias, never the icon that was current when that message was enqueued.
     */
    override fun setTaskDescription(taskDescription: TaskDescription) {
        recents.platformUpdate(taskDescription)
    }

    // flutter_local_notifications 19.5 supplies the task payload in an
    // immutable PendingIntent, but not a route. Flutter's embedding consumes
    // Intent.data on both cold launch and onNewIntent. Do not replay a task
    // when an old card is selected from Recents, or overwrite a widget URI.
    private fun routeNotification(source: Intent?) {
        if (source == null || source.data != null ||
            source.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0 ||
            source.action != "SELECT_NOTIFICATION") return
        val id = ReminderTap.taskId(source.getStringExtra("payload")) ?: return
        source.data = Uri.Builder().scheme("qdone").authority("task").appendPath(id).build()
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        // The system can restore a stopped MainActivity from saved state
        // while dispatching a fresh widget handoff. Claiming is itself
        // nonce-guarded/idempotent; a dead process has no nonce to replay.
        claimVoiceHandoff(intent)
        if (savedInstanceState == null) routeNotification(intent)
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        claimVoiceHandoff(intent)
        routeNotification(intent)
        super.onNewIntent(intent)
        notifyVoiceHandoff()
    }

    override fun onResume() {
        super.onResume()
        voiceMainResumed = true
        voiceInput?.onResume()
        notifyVoiceHandoff()
        val controller = launcherIdentity ?: return
        controller.restore { key ->
            if (!isFinishing && !isDestroyed) reflectChoice(key)
        }
    }

    override fun onPause() {
        voiceMainResumed = false
        voiceInput?.onPause()
        super.onPause()
        recents.refresh()
    }

    override fun onStop() {
        voiceInput?.onStop()
        super.onStop()
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<String>, results: IntArray) {
        if (code == VoiceInputHost.REQUEST_MIC) {
            voiceInput?.onGrant(results.firstOrNull() == android.content.pm.PackageManager.PERMISSION_GRANTED)
        }
        if (code == REQUEST_WIDGET_MIC) {
            val granted = results.firstOrNull() == PackageManager.PERMISSION_GRANTED
            widgetPermissionResult?.success(granted)
            widgetPermissionResult = null
        }
        super.onRequestPermissionsResult(code, permissions, results)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        voiceInput?.dispose()
        voiceInput = null
        widgetPermissionResult?.success(false)
        widgetPermissionResult = null
        voiceWidgetBridge?.setMethodCallHandler(null)
        voiceWidgetBridge = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private var pendingFileResult: MethodChannel.Result? = null
    private var pendingExportContent: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        voiceInput = VoiceInputHost(this, flutterEngine.dartExecutor.binaryMessenger)
        voiceWidgetBridge = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, VoiceWidgetActivity.CHANNEL).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "consumeHandoff" -> {
                        if (!voiceMainResumed) result.success(null)
                        else {
                            val value = VoiceWidgetHandoff.shared.consume()
                            handoffReady = false
                            result.success(value)
                        }
                    }
                    "requestPermission" -> {
                        // Explicit settings action, independent of recording;
                        // callback returns only permission status.
                        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED)
                            result.success(true)
                        else if (!voiceMainResumed || widgetPermissionResult != null ||
                            voiceInput?.isIdle() != true || !VoiceNative.available)
                            result.success(false)
                        else {
                            widgetPermissionResult = result
                            try { requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), REQUEST_WIDGET_MIC) }
                            catch (_: RuntimeException) { widgetPermissionResult = null; result.success(false) }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        }
        QDoneAbout.bind(this, flutterEngine.dartExecutor.binaryMessenger)
        launcherIdentity = QDoneLauncherIcon.install(this, flutterEngine.dartExecutor.binaryMessenger, ::reflectChoice)
        configureWidgetHost(flutterEngine)
        QDoneNotificationSettings.bind(this, flutterEngine.dartExecutor.binaryMessenger)
        registerKeeperPreview(flutterEngine)
        AssistantProfileHost.bind(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            HAPTICS_CHANNEL
        ).setMethodCallHandler { call, result ->
            if (call.method == "taskTap") {
                vibrateTaskTap()
                result.success(null)
            } else {
                result.notImplemented()
            }
        }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            FILES_CHANNEL
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "importBackup" -> startBackupImport(result)
                "exportBackup" -> {
                    val fileName = call.argument<String>("fileName") ?: DEFAULT_BACKUP_FILE
                    val content = call.argument<String>("content")
                    if (content == null) {
                        result.error("empty_export", "Backup content is empty.", null)
                    } else {
                        startBackupExport(fileName, content, result)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun configureWidgetHost(flutterEngine: FlutterEngine) {
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "qdone/widget_host"
        ).setMethodCallHandler { call, result ->
            val manager = AppWidgetManager.getInstance(this)
            val provider = ComponentName(this, QDoneWidgetProvider::class.java)
            val voiceProvider = ComponentName(this, QDoneVoiceWidgetProvider::class.java)
            val canPin = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                runCatching { manager.isRequestPinAppWidgetSupported }.getOrDefault(false)
            when (call.method) {
                "status" -> result.success(mapOf(
                    "installed" to manager.getAppWidgetIds(provider).size,
                    "voiceInstalled" to manager.getAppWidgetIds(voiceProvider).size,
                    "canPin" to canPin,
                    "canPinVoice" to canPin,
                    "appLabel" to applicationInfo.loadLabel(packageManager).toString()
                ))
                "requestPin", "requestPinVoice" -> result.success(
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && canPin) {
                        runCatching {
                            val target = if (call.method == "requestPinVoice" ||
                                call.argument<String>("kind") == "voice") voiceProvider else provider
                            manager.requestPinAppWidget(target, null, null)
                        }.getOrDefault(false)
                    } else false
                )
                else -> result.notImplemented()
            }
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        when (requestCode) {
            FILE_IMPORT_REQUEST -> completeBackupImport(resultCode, data)
            FILE_EXPORT_REQUEST -> completeBackupExport(resultCode, data)
        }
    }

    private fun startBackupImport(result: MethodChannel.Result) {
        if (pendingFileResult != null) {
            result.error("busy", "A file operation is already running.", null)
            return
        }
        pendingFileResult = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            putExtra(
                Intent.EXTRA_MIME_TYPES,
                arrayOf("application/json", "text/json", "text/plain", "application/octet-stream")
            )
        }
        runCatching {
            startActivityForResult(Intent.createChooser(intent, "Import QDone JSON"), FILE_IMPORT_REQUEST)
        }.onFailure {
            pendingFileResult = null
            result.error("open_failed", it.localizedMessage, null)
        }
    }

    private fun startBackupExport(
        fileName: String,
        content: String,
        result: MethodChannel.Result
    ) {
        if (pendingFileResult != null) {
            result.error("busy", "A file operation is already running.", null)
            return
        }
        pendingFileResult = result
        pendingExportContent = content
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "text/plain"
            putExtra(Intent.EXTRA_TITLE, fileName)
        }
        runCatching {
            startActivityForResult(Intent.createChooser(intent, "Export QDone JSON"), FILE_EXPORT_REQUEST)
        }.onFailure {
            pendingFileResult = null
            pendingExportContent = null
            result.error("save_failed", it.localizedMessage, null)
        }
    }

    private fun completeBackupImport(resultCode: Int, data: Intent?) {
        val result = pendingFileResult ?: return
        pendingFileResult = null
        if (resultCode != Activity.RESULT_OK) {
            result.success(null)
            return
        }
        val uri = data?.data
        if (uri == null) {
            result.success(null)
            return
        }
        runCatching {
            contentResolver.openInputStream(uri)?.bufferedReader(Charsets.UTF_8).use { reader ->
                reader?.readText()
            }
        }.onSuccess { content ->
            if (content == null) {
                result.error("read_failed", "Unable to read selected file.", null)
            } else {
                result.success(content)
            }
        }.onFailure {
            result.error("read_failed", it.localizedMessage, null)
        }
    }

    private fun completeBackupExport(resultCode: Int, data: Intent?) {
        val result = pendingFileResult ?: return
        val content = pendingExportContent
        pendingFileResult = null
        pendingExportContent = null
        if (resultCode != Activity.RESULT_OK) {
            result.success(false)
            return
        }
        val uri = data?.data
        if (uri == null || content == null) {
            result.success(false)
            return
        }
        runCatching {
            contentResolver.openOutputStream(uri)?.use { stream ->
                stream.write(content.toByteArray(Charsets.UTF_8))
            } ?: error("Unable to open selected file.")
        }.onSuccess {
            result.success(true)
        }.onFailure {
            result.error("save_failed", it.localizedMessage, null)
        }
    }

    private fun vibrateTaskTap() {
        val vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val manager = getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager
            manager.defaultVibrator
        } else {
            @Suppress("DEPRECATION")
            getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
        }

        if (!vibrator.hasVibrator()) return

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            vibrator.vibrate(
                VibrationEffect.createOneShot(
                    TASK_TAP_VIBRATION_MS,
                    VibrationEffect.DEFAULT_AMPLITUDE
                )
            )
        } else {
            @Suppress("DEPRECATION")
            vibrator.vibrate(TASK_TAP_VIBRATION_MS)
        }
    }

    private companion object {
        const val REQUEST_WIDGET_MIC = 0x514E
        const val HAPTICS_CHANNEL = "qdone/haptics"
        const val FILES_CHANNEL = "qdone/files"
        const val TASK_TAP_VIBRATION_MS = 18L
        const val FILE_IMPORT_REQUEST = 3401
        const val FILE_EXPORT_REQUEST = 3402
        const val DEFAULT_BACKUP_FILE = "qdone-backup.json"
    }
}
