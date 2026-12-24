package app.kuchie.extensions

import android.util.Base64
import android.util.LruCache
import eu.kanade.tachiyomi.source.model.SChapter
import eu.kanade.tachiyomi.source.model.SManga
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject

/**
 * What a source attached to a series or chapter for itself (`memo`), carried inside the URL the
 * app saves and sends back. The marker is the iPhone runtime's, so saved and synced series work
 * on both.
 */
internal object SourceMemo {

    private const val MARKER = "|mangayomi-memo|"
    private const val FLAGS = Base64.URL_SAFE or Base64.NO_WRAP or Base64.NO_PADDING

    // For a series saved before its source used memos, whose URL carries none.
    private val recent = LruCache<String, JsonObject>(2048)

    fun attach(sourceId: Long, url: String, memo: JsonObject): String {
        if (memo.isEmpty()) return url
        recent.put("$sourceId $url", memo)
        return url + MARKER + Base64.encodeToString(memo.toString().toByteArray(), FLAGS)
    }

    fun split(sourceId: Long, value: String): Pair<String, JsonObject> {
        val index = value.lastIndexOf(MARKER)
        val url = if (index < 0) value else value.substring(0, index)
        val memo = if (index < 0) {
            null
        } else {
            runCatching {
                val json = Base64.decode(value.substring(index + MARKER.length), FLAGS).decodeToString()
                Json.parseToJsonElement(json) as JsonObject
            }.getOrNull()
        }
        return url to (memo ?: recent.get("$sourceId $url") ?: JsonObject(emptyMap()))
    }
}

/** A field an extension may have left unset (`lateinit`). */
internal inline fun <T> orNull(read: () -> T): T? = try {
    read()
} catch (_: UninitializedPropertyAccessException) {
    null
}

internal fun SManga.wireUrl(sourceId: Long) = SourceMemo.attach(sourceId, orNull(::url).orEmpty(), memo)

internal fun SChapter.wireUrl(sourceId: Long) = SourceMemo.attach(sourceId, orNull(::url).orEmpty(), memo)
