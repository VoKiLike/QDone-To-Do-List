package com.volkoweb.qdone.voice

import android.content.Context
import org.json.JSONObject
import java.io.File
import java.io.FilterInputStream
import java.io.InputStream
import java.security.DigestInputStream
import java.security.MessageDigest
import java.util.concurrent.CancellationException
import java.util.zip.GZIPInputStream

/** Assets come from this APK only. Never fetch, trust an external path, or cache PCM. */
internal object VoiceBundle {
    private val names = listOf("en-ru-uk.tzf", "silero_vad.onnx")
    private const val REVISION = "0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239"
    private const val CAP = 64L * 1024 * 1024
    private val checked = mutableSetOf<String>()
    private fun MessageDigest.hex() = digest().joinToString("") { "%02x".format(it) }
    private fun hash() = MessageDigest.getInstance("SHA-256")
    private class Count(input: InputStream, val max: Long) : FilterInputStream(input) {
        var count = 0L
        override fun read(): Int = super.read().also { if (it >= 0) require(++count <= max) }
        override fun read(b: ByteArray, off: Int, len: Int): Int = `in`.read(b, off, len).also {
            if (it > 0) { count += it; require(count <= max) }
        }
    }

    fun paths(context: Context, cancelled: () -> Boolean): List<File> {
        val metadata = context.assets.open("voice_asr/manifest.json").bufferedReader().use { it.readText() }
        return install(context.noBackupFilesDir, metadata, { context.assets.open("voice_asr/$it") }, cancelled)
    }
    @Synchronized internal fun install(root: File, metadata: String, asset: (String) -> InputStream,
                                       cancelled: () -> Boolean): List<File> {
        fun alive() { if (cancelled()) throw CancellationException() }
        val manifest = JSONObject(metadata)
        require(manifest.getInt("schema_version") == 1 && manifest.getString("hf_revision") == REVISION)
        val rows = manifest.getJSONArray("files")
        require(rows.length() == names.size)
        val dir = File(root, "voice-asr/$REVISION")
        require(dir.isDirectory || dir.mkdirs())
        val buffer = ByteArray(64 * 1024)
        return names.mapIndexed { index, name ->
            alive()
            val row = rows.getJSONObject(index)
            require(row.getString("filename") == name && row.getString("asset") == "$name.qgz")
            val size = row.getLong("uncompressed_bytes")
            val packed = row.getLong("compressed_bytes")
            val expect = row.getString("uncompressed_sha256")
            require(size in 1..CAP && packed in 1..CAP)
            val file = File(dir, name)
            val key = "${file.absolutePath}:$expect"
            val valid = file.length() == size && (key in checked || file.inputStream().use { stream ->
                val digest = hash()
                while (true) {
                    alive()
                    val n = stream.read(buffer); if (n < 0) break
                    digest.update(buffer, 0, n)
                }
                digest.hex() == expect
            })
            if (!valid) {
                val temp = File(dir, "$name.part")
                val rawDigest = hash()
                val zipDigest = hash()
                try {
                    asset("$name.qgz").use { asset ->
                        val count = Count(asset, packed)
                        val digested = DigestInputStream(count, zipDigest)
                        GZIPInputStream(digested, buffer.size).use { gzip ->
                            var total = 0L
                            temp.outputStream().use { out ->
                                while (true) {
                                    alive()
                                    val n = gzip.read(buffer); if (n < 0) break
                                    total += n
                                    require(total <= size)
                                    rawDigest.update(buffer, 0, n); out.write(buffer, 0, n)
                                }
                                require(total == size)
                                out.fd.sync()
                            }
                            // The digest covers the entire distributed gzip file, not just
                            // the bytes needed by inflate; also account for a legal trailer.
                            while (digested.read(buffer) >= 0) { alive() }
                            require(count.count == packed && zipDigest.hex() == row.getString("compressed_sha256"))
                            require(rawDigest.hex() == expect)
                        }
                    }
                    alive()
                    require(temp.renameTo(file)) { "asset install failed" }
                } finally { temp.delete() }
            }
            checked.add(key)
            file
        }
    }
}
