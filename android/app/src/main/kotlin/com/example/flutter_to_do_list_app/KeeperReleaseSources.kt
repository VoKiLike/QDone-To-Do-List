package com.volkoweb.qdone

import java.net.URI

/** Local reviewed release metadata only, never URL from user input or imported archive. */
internal object KeeperReleaseSources {
    // No distribution URL until a maintainer publishes the actual immutable artifacts.
    private val published: Map<String, String> = emptyMap()

    fun all(): Map<String, String> = published.filter { (source, url) -> accepts(source, url) }

    fun accepts(source: String, raw: String): Boolean {
        val uri = runCatching { URI(raw) }.getOrNull() ?: return false
        if (uri.scheme != "https" || uri.userInfo != null || uri.port != -1 ||
            uri.rawQuery != null || uri.fragment != null || uri.rawPath != uri.path ||
            uri.normalize().rawPath != uri.rawPath) return false
        return when(source) {
            "huggingface" -> uri.host == "huggingface.co" &&
                Regex("^/[a-zA-Z0-9_-]+/[a-zA-Z0-9_.-]+/resolve/[a-f0-9]{40}/[a-zA-Z0-9_.-]+[.]qkeeper$").matches(uri.path)
            "qbix" -> uri.host == "qbixteam.ru" && uri.path.endsWith(".qkeeper") && uri.path.length > 9
            else -> false
        }
    }
}
