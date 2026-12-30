package com.volkoweb.qdone.voice

import org.json.JSONArray
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.ByteArrayOutputStream
import java.security.MessageDigest
import java.util.concurrent.CancellationException
import java.util.zip.GZIPOutputStream

class VoiceBundleTest {
    @get:Rule val temp = TemporaryFolder()
    private val raw = ByteArray(210_000) { (it % 213).toByte() }
    private val packed = ByteArrayOutputStream().let { out ->
        GZIPOutputStream(out).use { it.write(raw) }
        out.toByteArray()
    }
    private fun sha(bytes: ByteArray) = MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
    private fun manifest(size: Int = raw.size, zipHash: String = sha(packed)): String {
        val rows = JSONArray()
        for (f in listOf("en-ru-uk.tzf", "silero_vad.onnx")) rows.put(JSONObject().put("filename", f)
            .put("asset", "$f.qgz").put("uncompressed_bytes", size).put("compressed_bytes", packed.size)
            .put("compressed_sha256", zipHash).put("uncompressed_sha256", sha(raw)))
        return JSONObject().put("schema_version", 1).put("hf_revision", "0b8ad96c026b90e3d47e20fa2b3d7b0c87a68239")
            .put("files", rows).toString()
    }
    @Test fun boundedGzipInstallAndVerifiedCache() {
        var opens = 0
        val root = temp.newFolder()
        fun install() = VoiceBundle.install(root, manifest(), { opens++; packed.inputStream() }, { false })
        val files = install()
        assertEquals(2, opens); files.forEach { assertArrayEquals(raw, it.readBytes()) }
        assertEquals(files, install()); assertEquals(2, opens)
    }
    @Test fun oversizedInflateRejectedAndNoPartialPublished() {
        val root = temp.newFolder()
        assertThrows(IllegalArgumentException::class.java) {
            VoiceBundle.install(root, manifest(raw.size - 1), { packed.inputStream() }, { false })
        }
        assertTrue(root.walk().none { it.isFile })
    }
    @Test fun wrongCompressedHashRejectedEvenWhenRawIsGood() {
        val root = temp.newFolder()
        assertThrows(IllegalArgumentException::class.java) {
            VoiceBundle.install(root, manifest(zipHash = "0".repeat(64)), { packed.inputStream() }, { false })
        }
        assertTrue(root.walk().none { it.isFile })
    }
    @Test fun cancelNeverPublishesPartial() {
        val root = temp.newFolder()
        var steps = 0
        assertThrows(CancellationException::class.java) {
            VoiceBundle.install(root, manifest(), { packed.inputStream() }, { ++steps >= 3 })
        }
        assertTrue(root.walk().none { it.isFile })
    }
}
