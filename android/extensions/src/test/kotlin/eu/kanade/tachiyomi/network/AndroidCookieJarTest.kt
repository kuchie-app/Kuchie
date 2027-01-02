package eu.kanade.tachiyomi.network

import okhttp3.Cookie
import okhttp3.HttpUrl.Companion.toHttpUrl
import org.junit.Assert.assertEquals
import org.junit.Test

/** Android's CookieManager does not work in these tests, as on a phone without WebView. */
class AndroidCookieJarTest {

    private val jar = AndroidCookieJar()
    private val site = "https://manga.example/read/1".toHttpUrl()

    private fun save(vararg cookies: String) =
        jar.saveFromResponse(site, cookies.mapNotNull { Cookie.parse(site, it) })

    private fun names() = jar.loadForRequest(site).map { "${it.name}=${it.value}" }

    @Test
    fun `keeps a site's cookies without WebView`() {
        save("session=a; Path=/", "theme=dark; Path=/")
        save("session=b; Path=/")
        assertEquals(listOf("theme=dark", "session=b"), names())
        assertEquals(emptyList<Cookie>(), jar.loadForRequest("https://other.example/".toHttpUrl()))
    }

    @Test
    fun `drops an expired cookie`() {
        save("session=a; Path=/")
        save("session=; Path=/; Max-Age=0")
        assertEquals(emptyList<String>(), names())
    }

    @Test
    fun `removes the cookies named, or all`() {
        save("cf_clearance=a; Path=/", "session=b; Path=/", "theme=c; Path=/")
        assertEquals(1, jar.remove(site, listOf("cf_clearance")))
        assertEquals(listOf("session=b", "theme=c"), names())
        jar.removeAll()
        assertEquals(emptyList<String>(), names())
    }
}
