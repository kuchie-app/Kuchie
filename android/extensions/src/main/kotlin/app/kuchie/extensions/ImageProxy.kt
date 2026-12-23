package app.kuchie.extensions

import eu.kanade.tachiyomi.network.NetworkHelper
import eu.kanade.tachiyomi.source.model.Page
import eu.kanade.tachiyomi.source.online.HttpSource
import fi.iki.elonen.NanoHTTPD
import kotlinx.coroutines.runBlocking
import okhttp3.CacheControl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import java.io.FilterInputStream
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.security.MessageDigest
import java.security.SecureRandom

/**
 * Serves images through the extension's own client, for sources that decode, sign or unlock them
 * there. Everything else the app downloads itself.
 */
internal class ImageProxy(private val network: NetworkHelper) {

    var port = 0

    private sealed interface Entry {
        class Cover(val source: HttpSource, val url: String) : Entry
        class PageImage(val source: HttpSource, val page: Page) : Entry
    }

    private val salt = ByteArray(16).also(SecureRandom()::nextBytes)
    private val entries = object : LinkedHashMap<String, Entry>(16, 0.75f, true) {
        override fun removeEldestEntry(eldest: Map.Entry<String, Entry>) = size > 4096
    }

    fun cover(source: HttpSource, url: String): String {
        if (url.toHttpUrlOrNull() == null) return url
        return register("${source.id} cover $url", Entry.Cover(source, url))
    }

    fun page(source: HttpSource, index: Int, page: Page): String =
        register("${source.id} page $index ${page.url} ${page.imageUrl}", Entry.PageImage(source, page))

    /** Whether only the extension's client can fetch [page]'s image. */
    fun isNeeded(source: HttpSource, page: Page): Boolean {
        val url = page.imageUrl?.takeUnless { '#' in it }?.toHttpUrlOrNull() ?: return true
        if (changesRequests(source.client, network.client)) return true
        return listOfNotNull(url, source.baseUrl.toHttpUrlOrNull()).any { site ->
            network.cookieJar.get(site).any { it.name == "cf_clearance" }
        }
    }

    private fun changesRequests(own: OkHttpClient, shared: OkHttpClient) = own !== shared && (
        own.interceptors != shared.interceptors ||
            own.networkInterceptors != shared.networkInterceptors ||
            own.authenticator !== shared.authenticator ||
            own.cookieJar !== shared.cookieJar ||
            own.hostnameVerifier != shared.hostnameVerifier ||
            own.proxy != shared.proxy
        )

    private fun register(key: String, entry: Entry): String {
        // Salted, so another app that finds the port cannot tell what is being read.
        val digest = MessageDigest.getInstance("SHA-256").apply { update(salt) }
        val token = digest.digest(key.toByteArray()).toHex()
        synchronized(entries) { entries[token] = entry }
        return "http://127.0.0.1:$port/image/$token"
    }

    fun serve(token: String): NanoHTTPD.Response? {
        val entry = synchronized(entries) { entries[token] } ?: return null
        val response = when (entry) {
            is Entry.Cover -> attempt { fetchCover(entry) }
            is Entry.PageImage -> attempt { fetchPage(entry) }
        }
        return ImageResponse(response)
    }

    private fun fetchCover(entry: Entry.Cover): Response {
        val request = Request.Builder()
            .url(entry.url)
            .headers(entry.source.headers)
            // The app keeps covers itself; the small shared cache is for the extensions' pages.
            .cacheControl(CacheControl.Builder().noStore().build())
            .build()
        return entry.source.client.newCall(request).execute()
    }

    private fun fetchPage(entry: Entry.PageImage): Response = runBlocking {
        val page = entry.page
        if (page.imageUrl.isNullOrEmpty()) page.imageUrl = entry.source.getImageUrl(page)
        entry.source.client.newBuilder().cache(null).build()
            .newCall(entry.source.hostImageRequest(page)).execute()
    }

    private inline fun attempt(fetch: () -> Response): Response {
        var tries = 0
        while (true) {
            tries++
            val response = try {
                fetch()
            } catch (error: IOException) {
                if (tries == TRIES) throw error
                continue
            }
            if (response.isSuccessful) return response
            response.close()
            if (tries == TRIES || response.code !in TRANSIENT) {
                throw eu.kanade.tachiyomi.network.HttpException(response.code)
            }
        }
    }

    private companion object {
        const val TRIES = 2
        val TRANSIENT = setOf(408, 425, 429, 500, 502, 503, 504) + (520..527)
    }
}

/** Passes an image on as it arrives, so a large page is never held in memory whole. */
private class ImageResponse private constructor(private val body: Body, type: String) :
    NanoHTTPD.Response(Status.OK, type, body, body.length) {

    constructor(response: Response) : this(
        Body(response),
        response.body.contentType()?.toString() ?: "application/octet-stream",
    )

    init {
        addHeader("Cache-Control", "private, max-age=86400")
    }

    override fun send(outputStream: OutputStream) {
        try {
            super.send(outputStream)
        } finally {
            // NanoHTTPD swallows a failure and would wait for the next request on a connection
            // whose reader still expects the rest of this image.
            if (!body.ended) closeConnection(true)
            body.close()
        }
    }

    private class Body(response: Response) : FilterInputStream(response.body.byteStream()) {
        val length = response.body.contentLength()
        private var read = 0L
        private var finished = false
        val ended get() = finished || read == length

        override fun read(): Int = `in`.read().also { count(if (it < 0) -1 else 1) }

        override fun read(buffer: ByteArray, offset: Int, count: Int): Int =
            `in`.read(buffer, offset, count).also(::count)

        override fun available() = 0

        private fun count(bytes: Int) {
            if (bytes < 0) finished = true else read += bytes
        }
    }
}
