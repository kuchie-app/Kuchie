package eu.kanade.tachiyomi.network

import android.webkit.CookieManager
import okhttp3.Cookie
import okhttp3.CookieJar
import okhttp3.HttpUrl
import java.util.concurrent.TimeUnit

class AndroidCookieJar : CookieJar {

    /** When WebView was found missing. Android takes a second to say so, for every request. */
    @Volatile
    private var missingAt: Long? = null

    /** Null on a phone without WebView, and while its store updates it. */
    private val manager: CookieManager?
        get() {
            missingAt?.let { if (System.nanoTime() - it < ASK_AGAIN_AFTER) return null }
            return try {
                CookieManager.getInstance().also { missingAt = null }
            } catch (_: Throwable) {
                missingAt = System.nanoTime()
                null
            }
        }

    /** The cookies while there is no [manager], so sources keep working. Kept until Kuchie closes. */
    private val own = ArrayList<Cookie>()

    override fun saveFromResponse(url: HttpUrl, cookies: List<Cookie>) {
        val manager = manager
        if (manager == null) {
            synchronized(own) {
                for (cookie in cookies) {
                    own.removeAll { it.name == cookie.name && it.domain == cookie.domain && it.path == cookie.path }
                    own += cookie
                }
            }
            return
        }
        val urlString = url.toString()

        cookies.forEach { manager.setCookie(urlString, it.toString()) }
    }

    override fun loadForRequest(url: HttpUrl): List<Cookie> {
        return get(url)
    }

    fun get(url: HttpUrl): List<Cookie> {
        val manager = manager ?: return synchronized(own) {
            own.removeAll { it.expiresAt <= System.currentTimeMillis() }
            own.filter { it.matches(url) }
        }
        val cookies = manager.getCookie(url.toString())

        return if (cookies != null && cookies.isNotEmpty()) {
            cookies.split(";").mapNotNull { Cookie.parse(url, it) }
        } else {
            emptyList()
        }
    }

    fun remove(url: HttpUrl, cookieNames: List<String>? = null, maxAge: Int = -1): Int {
        val manager = manager ?: return synchronized(own) {
            val gone = own.filter { it.matches(url) && (cookieNames == null || it.name in cookieNames) }
            own.removeAll(gone.toSet())
            gone.size
        }
        val urlString = url.toString()
        val cookies = manager.getCookie(urlString) ?: return 0

        fun List<String>.filterNames(): List<String> {
            return if (cookieNames != null) {
                this.filter { it in cookieNames }
            } else {
                this
            }
        }

        return cookies.split(";")
            .map { it.substringBefore("=") }
            .filterNames()
            .onEach { manager.setCookie(urlString, "$it=;Max-Age=$maxAge") }
            .count()
    }

    fun removeAll() {
        synchronized(own) { own.clear() }
        manager?.removeAllCookies {}
    }

    private companion object {
        val ASK_AGAIN_AFTER: Long = TimeUnit.MINUTES.toNanos(1)
    }
}
