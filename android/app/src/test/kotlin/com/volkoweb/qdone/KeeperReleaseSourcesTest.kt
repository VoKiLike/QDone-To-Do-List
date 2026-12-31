package com.volkoweb.qdone

import org.junit.Assert.*
import org.junit.Test

class KeeperReleaseSourcesTest {
    @Test fun onlyOwnerApprovedRepositoryPageIsOffered() {
        val hf = "https://huggingface.co/QBiXTeam/keeper-lite"
        assertEquals(mapOf("huggingface" to hf), KeeperReleaseSources.all())
        assertTrue(KeeperReleaseSources.accepts("huggingface", hf))
        // No guessed download, mutable revision, arbitrary repository or credential.
        for (invalid in listOf(
                "$hf/resolve/main/model.qkeeper", "$hf/resolve/${"a".repeat(40)}/model.qkeeper",
                "$hf?token=x", "$hf#fragment", "$hf/",
                hf.replace("https:", "http:"),
                hf.replace("huggingface.co", "huggingface.co.example"),
                hf.replace("QBiXTeam", "another-team"),
                hf.replace("/keeper-lite", "/../keeper-lite"),
                hf.replace("/keeper-lite", "/%2E%2E/keeper-lite"),
                hf.replace("huggingface.co", "user@huggingface.co"),
                hf.replace("huggingface.co", "huggingface.co:443"))) {
            assertFalse(invalid, KeeperReleaseSources.accepts("huggingface", invalid))
        }
        assertFalse(KeeperReleaseSources.accepts("unknown", hf))
        assertFalse(KeeperReleaseSources.accepts("qbix", "https://example.com/model.qkeeper"))
        // Future owner-reviewed backup mirror may be supported, but isn't listed today.
        assertFalse(KeeperReleaseSources.all().containsKey("qbix"))
    }
}
