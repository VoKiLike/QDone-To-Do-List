package com.volkoweb.qdone

import java.net.URI

/** Local reviewed release metadata only, never URL from user input or imported archive. */
internal object KeeperReleaseSources {
    // Repository landing page is reviewed by the owner; availability and any
    // authentication are managed by the external browser, not by QDone.
    // No direct .qkeeper URI until an immutable artifact is actually published.
    const val HF_REPOSITORY = "https://huggingface.co/QBiXTeam/keeper-lite"
    private val published: Map<String, String> = mapOf("huggingface" to HF_REPOSITORY)

    fun all(): Map<String, String> = published.filter { (source, url) -> accepts(source, url) }

    fun accepts(source: String, raw: String): Boolean {
        val uri = runCatching { URI(raw) }.getOrNull() ?: return false
        if (uri.scheme != "https" || uri.userInfo != null || uri.port != -1 ||
            uri.rawQuery != null || uri.fragment != null || uri.rawPath != uri.path ||
            uri.normalize().rawPath != uri.rawPath) return false
        return when(source) {
            "huggingface" -> uri.host == "huggingface.co" &&
                uri.path == "/QBiXTeam/keeper-lite" && raw == HF_REPOSITORY
            "qbix" -> uri.host == "qbixteam.ru" && uri.path.endsWith(".qkeeper") && uri.path.length > 9
            else -> false
        }
    }
}
