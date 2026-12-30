package com.volkoweb.qdone.voice

import android.app.KeyguardManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PersistableBundle
import android.view.WindowManager
import com.volkoweb.qdone.QDoneLauncherIcon
import com.volkoweb.qdone.QDoneWidgetProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.android.FlutterActivityLaunchConfigs
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * User-launched, private Activity only. Translucent Flutter engine runs the
 * isolated voice entrypoint; it is destroyed with this window. The launcher
 * shows through the untouched backdrop while system dim affects only the
 * content behind it. No overlay, background service or task database in here.
 */
class VoiceWidgetActivity : FlutterActivity() {
    private var input: VoiceInputHost? = null
    private var bridge: MethodChannel? = null
    private var accepted = false
    private var foreground = false
    private var handingOff = false
    private val handler = Handler(Looper.getMainLooper())

    override fun getDartEntrypointFunctionName() = "qdoneVoicePopupMain"
    override fun getBackgroundMode() = FlutterActivityLaunchConfigs.BackgroundMode.transparent
    override fun shouldDestroyEngineWithHost() = true
    override fun shouldRestoreAndSaveState() = false

    // There are no package URLs, persisted routes or inherited host extras
    // consumed by this dedicated engine.
    override fun shouldHandleDeeplinking() = false
    override fun getInitialRoute() = "/"

    private fun unlocked() = getSystemService(KeyguardManager::class.java)?.isDeviceLocked != true
    private fun validate(source: Intent?): Boolean {
        if (source?.action != ACTION_OPEN || !unlocked()) return false
        val uri = source.data ?: return false
        if (uri.scheme != "qdone-widget" || uri.authority != "voice" || uri.pathSegments.size != 2) return false
        val id = uri.pathSegments[1].toIntOrNull() ?: return false
        val expected = when (uri.pathSegments[0]) {
            "voice" -> "com.volkoweb.qdone.QDoneVoiceWidgetProvider"
            "agenda" -> "com.volkoweb.qdone.QDoneWidgetProvider"
            else -> return false
        }
        val provider = AppWidgetManager.getInstance(this).getAppWidgetInfo(id)?.provider
        return provider?.packageName == packageName && provider.className == expected
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        accepted = savedInstanceState == null && validate(intent) &&
            (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) == 0
        super.onCreate(null)
        if (!accepted) {
            finish(); return
        }
        window.addFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND)
        window.setDimAmount(.54f)
        // Do not set WindowManager.LayoutParams.alpha: the text, painter and
        // controls are opaque. The panel background alone follows the slider.
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        // This entrypoint needs only our local channels. Do not initialize the
        // other engine's notifications, widget plugins, KEEPER or DB here.
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        input = VoiceInputHost(this, messenger)
        bridge = MethodChannel(messenger, CHANNEL).apply {
            setMethodCallHandler { call, result ->
                if (!accepted || isFinishing || isDestroyed) {
                    result.success(false); return@setMethodCallHandler
                }
                when (call.method) {
                    "appearance" -> {
                        val (theme, alpha) = QDoneWidgetProvider.widgetAppearance(this@VoiceWidgetActivity)
                        result.success(mapOf("theme" to theme, "transparency" to alpha))
                    }
                    "copy" -> {
                        val text = call.argument<String>("text").orEmpty()
                        result.success(canCopyVisibleText(text) && copy(text))
                    }
                    "openKeeper" -> {
                        val text = call.argument<String>("text").orEmpty()
                        result.success(isReadyForTransfer(text) && openKeeper(text))
                    }
                    "dismiss" -> {
                        input?.onPause()
                        result.success(null)
                        finish()
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    private fun canCopyVisibleText(text: String) = foreground && hasWindowFocus() && unlocked() &&
        !handingOff && text.isNotBlank() && text.length <= VoiceWidgetHandoff.MAX_TEXT

    // Copy is an explicit snapshot of visible words (including a live partial).
    // Only the reviewed final text may enter KEEPER after the worker went idle.
    private fun isReadyForTransfer(text: String) =
        canCopyVisibleText(text) && input?.isIdle() == true

    private fun copy(text: String): Boolean = runCatching {
        val clip = ClipData.newPlainText("QDone", text)
        // User dictated potentially sensitive personal data. Prevent Android
        // 13+ clipboard preview from exposing its content, using the stable
        // documented extra key (safe on the older supported SDKs too).
        clip.description.extras = PersistableBundle().apply {
            putBoolean("android.content.extra.IS_SENSITIVE", true)
        }
        getSystemService(ClipboardManager::class.java).setPrimaryClip(clip)
        true
    }.getOrDefault(false)

    private fun openKeeper(text: String): Boolean {
        val handoff = VoiceWidgetHandoff.shared
        val token = handoff.offer(text) ?: return false
        // Expire even if the opening transaction is not consumed. No service is
        // started, and this lambda retains no dictated text or Activity.
        handler.postDelayed({ handoff.expire() }, 120_000L)
        handingOff = true
        val destination = Uri.parse("qdone://assistant")
        val launch = fun(): Intent = QDoneLauncherIcon.widgetLaunchIntent(this, destination).apply {
            action = VoiceWidgetHandoff.ACTION
            putExtra(VoiceWidgetHandoff.EXTRA_TOKEN, token)
        }
        try {
            // Alias may change while this window is present. Resolve current
            // alias anew once when an actual launch fails.
            try { startActivity(launch()) }
            catch (_: android.content.ActivityNotFoundException) { startActivity(launch()) }
            finish()
            return true
        } catch (_: RuntimeException) {
            handoff.revoke(token); handingOff = false
            return false
        }
    }

    override fun onResume() {
        super.onResume()
        if (!accepted || !unlocked()) { finish(); return }
        foreground = true
        input?.onResume()
    }
    override fun onPause() {
        foreground = false
        input?.onPause()
        super.onPause()
    }
    override fun onStop() {
        input?.onStop()
        super.onStop()
        // Once the user really leaves this foreground widget surface it cannot
        // reappear with old text or begin recording from recents.
        finish()
    }
    override fun onRequestPermissionsResult(code: Int, permissions: Array<String>, results: IntArray) {
        if (code == VoiceInputHost.REQUEST_MIC)
            input?.onGrant(results.firstOrNull() == android.content.pm.PackageManager.PERMISSION_GRANTED)
        super.onRequestPermissionsResult(code, permissions, results)
    }
    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        input?.dispose(); input = null
        bridge?.setMethodCallHandler(null); bridge = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    companion object {
        const val CHANNEL = "qdone/voice_widget"
        private const val ACTION_OPEN = "com.volkoweb.qdone.VOICE_WIDGET_OPEN"
        fun pendingIntent(context: Context, source: String, widgetId: Int): PendingIntent {
            require(source == "agenda" || source == "voice")
            val intent = Intent(context, VoiceWidgetActivity::class.java).apply {
                action = ACTION_OPEN
                data = Uri.Builder().scheme("qdone-widget").authority("voice")
                    .appendPath(source).appendPath(widgetId.toString()).build()
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            }
            // The only sender here is the launcher with a user tap. Don't
            // delegate broad background launches; creator's visible-app mode
            // is available on API 36, older launchers already handle widget
            // activity PendingIntents. No broadcast trampoline.
            return PendingIntent.getActivity(context, widgetId, intent,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        }
    }
}
