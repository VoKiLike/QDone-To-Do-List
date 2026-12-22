package com.volkoweb.qdone

import android.app.ActivityManager
import android.content.Context
import android.os.Build
import android.os.StatFs
import android.util.AtomicFile
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.File
import java.io.FileNotFoundException
import java.util.concurrent.Executors

/** Stores a tiny explicit profile away from both user exports and OS backup.
 * Does not load/download models and never sees tasks or conversations.
 * Serializes updates and reads off the UI thread, no profile values in logs.
 */
object AssistantProfileHost {
    private val worker by lazy { Executors.newSingleThreadExecutor() }
    private val limits = mapOf("name" to 48, "preferences" to 140, "facts" to 240)
    fun bind(context: Context, messenger: BinaryMessenger) {
        val app = context.applicationContext
        MethodChannel(messenger, "qdone/assistant_private").setMethodCallHandler { call, result ->
            worker.execute {
                try {
                    val file = AtomicFile(File(app.noBackupFilesDir, "qdone_assistant_profile_v1.json"))
                    when (call.method) {
                        "readProfile" -> {
                            val stream = try { file.openRead() } catch (_: FileNotFoundException) {
                                result.success(null); return@execute
                            }
                            val json = stream.use {
                                require(it.channel.size() <= 8192L)
                                JSONObject(it.bufferedReader(Charsets.UTF_8).readText())
                            }
                            result.success(limits.mapValues { (k, limit) ->
                                (json.get(k) as String).also { require(it.codePointCount(0, it.length) <= limit) }
                            })
                        }
                        "saveProfile" -> {
                            val obj = JSONObject()
                            for ((k, limit) in limits) {
                                val v = call.argument<String>(k) ?: error("Missing field")
                                require(v.codePointCount(0, v.length) <= limit)
                                obj.put(k, v)
                            }
                            val out = file.startWrite()
                            try {
                                out.write(obj.toString().toByteArray(Charsets.UTF_8)); file.finishWrite(out)
                            } catch (e: Exception) { file.failWrite(out); throw e }
                            result.success(null)
                        }
                        "deleteProfile" -> {
                            file.delete()
                            if (file.baseFile.exists() || File(file.baseFile.path + ".bak").exists()) error("Delete failed")
                            result.success(null)
                        }
                        "hardware" -> {
                            val am = app.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
                            val mi = ActivityManager.MemoryInfo()
                            am.getMemoryInfo(mi)
                            val abi = System.getProperty("os.arch") ?: "?"
                            result.success(mapOf("processAbi" to abi, "api" to Build.VERSION.SDK_INT,
                                "ramTotal" to mi.totalMem, "ramAvailable" to mi.availMem,
                                "lowMemory" to mi.lowMemory, "pressureThreshold" to mi.threshold,
                                "diskAvailable" to StatFs(app.filesDir.path).availableBytes))
                        }
                        else -> result.notImplemented()
                    }
                } catch (_: Exception) {
                    result.error("assistant_storage", "Local assistant action unavailable", null)
                }
            }
        }
    }
}
