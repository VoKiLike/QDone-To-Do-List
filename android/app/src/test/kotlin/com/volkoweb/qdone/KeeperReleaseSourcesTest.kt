package com.volkoweb.qdone

import org.junit.Assert.*
import org.junit.Test

class KeeperReleaseSourcesTest {
    @Test fun closedPreviewNeverOpensGuessedOrMutableFiles() {
        assertTrue(KeeperReleaseSources.all().isEmpty())
        val rev = "a".repeat(40)
        val hf = "https://huggingface.co/fixture/fixture/resolve/$rev/model.qkeeper"
        assertTrue(KeeperReleaseSources.accepts("huggingface",hf))
        assertTrue(KeeperReleaseSources.accepts("qbix","https://qbixteam.ru/releases/v1/model.qkeeper"))
        for (invalid in listOf(hf.replace(rev,"main"),hf.replace("https:","http:"),
                hf.replace("huggingface.co","huggingface.co.example"), "$hf?token=x", "$hf#fragment",
                hf.replace("/fixture/", "/../fixture/"), hf.replace("/fixture/", "/%2E%2E/"))) {
            assertFalse(invalid,KeeperReleaseSources.accepts("huggingface",invalid))
        }
        assertFalse(KeeperReleaseSources.accepts("unknown",hf))
        assertFalse(KeeperReleaseSources.accepts("qbix","https://example.com/model.qkeeper"))
    }
}
