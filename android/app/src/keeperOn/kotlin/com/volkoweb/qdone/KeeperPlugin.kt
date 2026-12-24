package com.volkoweb.qdone

import android.app.Activity
import android.content.Intent
import android.os.Handler
import android.os.Looper
import com.volkoweb.qdone.keeper.KeeperPack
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
import java.util.concurrent.Executors

internal fun registerKeeperPreview(engine: FlutterEngine) {
    if (!engine.plugins.has(KeeperPlugin::class.java)) engine.plugins.add(KeeperPlugin())
}

/** Local, explicitly selected bytes only. No permissions, network, tasks database or scheduler. */
internal class KeeperPlugin : FlutterPlugin, ActivityAware, PluginRegistry.ActivityResultListener, MethodChannel.MethodCallHandler {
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
    }
    private fun closeSession() {
        val old = session
        session = null; version = null
        old?.close()
    }
    private fun openCurrent(): KeeperSession {
        val checked = KeeperPack.verify(directory)
        return KeeperSession(directory).also { session = it; version = checked }
    }
    private fun finishPrevious() {
        // Once current has opened, cleanup can retry on next load.
        try { KeeperInstall.finish(previous) } catch (_:Exception) {}
    }
    private fun load(): KeeperSession {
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
                val value = block()
                main.post { if (attached) result.success(value) }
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
                closeSession()
                KeeperInstall.clear(stage); KeeperInstall.clear(previous); KeeperInstall.clear(directory)
                true
            }
            "import" -> {
                val a=activity?.activity
                if (a==null || pending!=null) { result.error("busy","Выбор файла пока недоступен.",null);return }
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
            KeeperInstall.recover(directory, previous)
            KeeperInstall.clear(stage)
            if(!stage.mkdir())error("staging")
            try{
                val input=resolver.openInputStream(uri)?:error("file unavailable")
                val selected = input.use { KeeperPack.unpack(it,stage) }
                val candidate=KeeperSession(stage)
                try { check(candidate.predict("Напомни купить хлеб","").containsKey("intent")) }
                finally { candidate.close() }
                // A verified, explicitly selected different release replaces only the model.
                // A same-release import is a no-op if the old install still opens.
                if (directory.exists()) {
                    try {
                        val verified = KeeperPack.verify(directory)
                        load()
                        if (verified == selected && version == selected &&
                            KeeperPack.verify(directory) == selected) return@run true
                        // Cleanup if a previous interrupted transaction just reopened.
                        finishPrevious()
                    } catch (e:Exception) { closeSession() }
                }
                closeSession()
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
                true
            } finally { if(stage.exists())stage.deleteRecursively() }
        }
        return true
    }
}
