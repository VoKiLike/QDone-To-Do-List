package com.volkoweb.qdone

import android.app.Activity
import android.content.Intent
import android.os.Handler
import android.os.Looper
import com.volkoweb.qdone.keeper.KeeperPack
import com.volkoweb.qdone.keeper.KeeperHub
import com.volkoweb.qdone.keeper.KeeperInstall
import com.volkoweb.qdone.keeper.KeeperSession
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import java.io.File
import java.io.InputStream
import java.util.concurrent.Executors

internal fun registerKeeperPreview(engine: FlutterEngine) {
    if (!engine.plugins.has(KeeperPlugin::class.java)) engine.plugins.add(KeeperPlugin())
}

/** Only an explicit hubInstall opens HTTPS. Prediction and local import never use the network. */
internal class KeeperPlugin : FlutterPlugin, ActivityAware, PluginRegistry.ActivityResultListener, MethodChannel.MethodCallHandler {
    private companion object {
        // App engines share the same private model directories; never rotate a
        // directory underneath another engine's prediction, import or removal.
        val filesLock = Any()
        val epoch = java.util.concurrent.atomic.AtomicLong()
        val remoteLease = java.util.concurrent.atomic.AtomicBoolean()
    }
    private var sessionEpoch = -1L
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var activity: ActivityPluginBinding? = null
    private lateinit var channel: MethodChannel
    private lateinit var directory: File
    private lateinit var stage: File
    private lateinit var previous: File
    private var version: String? = null // worker only
    private var pending: MethodChannel.Result? = null
    private var session: KeeperSession? = null // worker only
    @Volatile private var hub: KeeperHub? = null
    private var attached = false

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        directory = File(binding.applicationContext.noBackupFilesDir, "keeper-lite-v09")
        stage = File(directory.parentFile, "keeper-stage-v09")
        previous = File(directory.parentFile, "keeper-previous-v09")
        channel = MethodChannel(binding.binaryMessenger, "qdone/keeper_lite_09")
        attached = true
        channel.setMethodCallHandler(this)
    }
    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        attached = false
        hub?.cancel()
        channel.setMethodCallHandler(null)
        worker.execute { closeSession() }
        worker.shutdown()
    }
    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activity = binding; binding.addActivityResultListener(this)
    }
    override fun onDetachedFromActivityForConfigChanges() {
        activity?.removeActivityResultListener(this); activity = null
    }
    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) = onAttachedToActivity(binding)
    override fun onDetachedFromActivity() {
        onDetachedFromActivityForConfigChanges()
        pending?.success(false); pending = null
        hub?.cancel()
    }
    private fun closeSession() {
        val old = session
        session = null; version = null
        old?.close()
    }
    private fun openCurrent(): KeeperSession {
        val checked = KeeperPack.verify(directory)
        return KeeperSession(directory).also { session = it; version = checked; sessionEpoch = epoch.get() }
    }
    private fun finishPrevious() {
        // Once current has opened, cleanup can retry on next load.
        try { KeeperInstall.finish(previous) } catch (_:Exception) {}
    }
    private fun load(): KeeperSession {
        if (session != null && sessionEpoch != epoch.get()) closeSession()
        return session ?: run {
            KeeperInstall.recover(directory, previous)
            val opened = try { openCurrent() }
            catch (first:Exception) {
                if (!previous.exists()) throw first
                try {
                    KeeperPack.verify(previous)
                    KeeperInstall.rollback(directory, previous)
                    openCurrent()
                } catch (recovery:Exception) { first.addSuppressed(recovery); throw first }
            } catch (first:LinkageError) {
                if (!previous.exists()) throw first
                try {
                    KeeperPack.verify(previous)
                    KeeperInstall.rollback(directory, previous)
                    openCurrent()
                } catch (recovery:Exception) { first.addSuppressed(recovery); throw first }
            }
            finishPrevious()
            opened
        }
    }
    private fun run(result: MethodChannel.Result, block: () -> Any?) {
        worker.execute {
            try {
                val value = synchronized(filesLock) { block() }
                main.post { if (attached) result.success(value) }
            } catch (e: KeeperHub.Problem) {
                main.post { if (attached) result.error(e.code, "Не удалось завершить установку.", null) }
            } catch (e: KeeperPack.Incompatible) {
                main.post { if (attached) result.error("incompatible", "Версия протокола модели не поддерживается.", null) }
            } catch (e: Exception) {
                main.post { if (attached) result.error(if(e is IllegalArgumentException) "input" else "model", "Проверьте комплект Кипера или сократите запись.", null) }
            } catch (e: LinkageError) {
                main.post { if (attached) result.error("abi", "Эта сборка среды выполнения не подходит устройству.", null) }
            }
        }
    }
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "status" -> run(result) {
                if (!directory.exists() && !previous.exists()) "absent"
                else { load(); "ready:${checkNotNull(version)}" }
            }
            "predict" -> {
                val text=call.argument<String>("text").orEmpty()
                val context=call.argument<String>("context").orEmpty()
                if(text.isBlank() || text.length>2000 || context.length>1200) { result.error("input","Сократите запись.",null); return }
                run(result) { load().predict(text,context) }
            }
            "release" -> run(result) { closeSession(); null }
            "remove" -> run(result) {
                closeSession(); epoch.incrementAndGet()
                KeeperInstall.clear(stage); KeeperInstall.clear(previous); KeeperInstall.clear(directory)
                true
            }
            "hubProgress" -> {
                val h = hub
                result.success(if (h == null) null else mapOf("phase" to h.phase, "received" to h.received, "expected" to h.expected))
            }
            "hubCancel" -> result.success(hub?.cancel() ?: false)
            "hubInstall" -> {
                val args = call.arguments as? Map<*, *>
                val raw = args?.get("url")
                if (args == null || args.keys.any { it != "url" } || (raw != null && raw !is String)) {
                    result.error("url", "Некорректная ссылка.", null); return
                }
                val url = raw as? String
                if (activity == null || hub != null || pending != null || !remoteLease.compareAndSet(false,true)) {
                    result.error("busy", "Установка уже выполняется или окно закрыто.", null); return
                }
                val h = KeeperHub()
                hub = h
                run(result) {
                    try {
                        h.run(url) { input -> installFrom(input, h) }
                        true
                    } catch (e: java.io.IOException) {
                        if (e !is KeeperHub.Problem && e !is KeeperPack.Incompatible && h.phase == "loading") {
                            throw KeeperHub.Problem("network")
                        }
                        throw e
                    } finally { hub = null; remoteLease.set(false) }
                }
            }
            "import" -> {
                val a=activity?.activity
                if (a==null || pending!=null || hub!=null) { result.error("busy","Выбор файла пока недоступен.",null);return }
                pending=result
                try { a.startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE); type="*/*"
                }, 52721) } catch (e:Exception) { pending=null; result.error("picker","Не удалось выбрать локальный файл.",null) }
            }
            else -> result.notImplemented()
        }
    }
    override fun onActivityResult(requestCode:Int,resultCode:Int,data:Intent?):Boolean {
        if(requestCode!=52721)return false
        val r=pending?:return true
        pending=null
        val resolver=activity?.activity?.applicationContext?.contentResolver
        val uri=data?.data
        if(resultCode!=Activity.RESULT_OK || uri==null || resolver==null){r.success(false);return true}
        run(r) {
            val input=resolver.openInputStream(uri)?:error("file unavailable")
            input.use { installFrom(it, null) }
        }
        return true
    }
    private fun installFrom(input:InputStream,h:KeeperHub?):Boolean {
            KeeperInstall.recover(directory, previous)
            KeeperInstall.clear(stage)
            if(!stage.mkdir())error("staging")
            try{
                val candidateVersion = if (h == null) KeeperPack.unpack(input,stage) else KeeperPack.unpackSigned(input,stage)
                val candidate=KeeperSession(stage)
                try { check(candidate.predict("Напомни купить хлеб","").containsKey("intent")) }
                finally { candidate.close() }
                // A verified, explicitly selected different release replaces only the model.
                // Explicit import also permits replacing legacy bytes with a signed envelope.
                if (directory.exists()) {
                    try {
                        load()
                        // Cleanup if a previous interrupted transaction just reopened.
                        finishPrevious()
                    } catch (e:Exception) { closeSession() }
                }
                // load() may have recovered a newer previous release. Compare
                // the actually opened version, not a stale directory snapshot.
                val currentVersion = version
                if(h != null && currentVersion!=null && KeeperHub.compareVersions(candidateVersion,currentVersion)<0) {
                    throw KeeperHub.Problem("older")
                }
                h?.beginCommit()
                closeSession(); epoch.incrementAndGet()
                KeeperInstall.promote(directory,stage,previous)
                try { openCurrent() }
                catch (failure:Exception) {
                    try { closeSession(); KeeperInstall.rollback(directory,previous) }
                    catch (recovery:Exception) { failure.addSuppressed(recovery) }
                    throw failure
                } catch (failure:LinkageError) {
                    try { closeSession(); KeeperInstall.rollback(directory,previous) }
                    catch (recovery:Exception) { failure.addSuppressed(recovery) }
                    throw failure
                }
                // A cleanup error must not falsely report a completed swap as a failed import.
                // Recovery will retry cleanup after restart.
                finishPrevious()
                return true
            } finally { if(stage.exists())stage.deleteRecursively() }
    }
}
