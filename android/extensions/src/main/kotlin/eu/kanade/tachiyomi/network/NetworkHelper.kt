package eu.kanade.tachiyomi.network

import android.content.Context
import eu.kanade.tachiyomi.network.interceptor.CloudflareInterceptor
import eu.kanade.tachiyomi.network.interceptor.UncaughtExceptionInterceptor
import eu.kanade.tachiyomi.network.interceptor.UserAgentInterceptor
import eu.kanade.tachiyomi.util.system.WebViewUtil
import okhttp3.Cache
import okhttp3.Dns
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.OkHttpClient
import okhttp3.dnsoverhttps.DnsOverHttps
import java.io.File
import java.net.InetAddress
import java.util.concurrent.TimeUnit

/**
 * The network extensions share. Adapted from Mihon's NetworkHelper: Kuchie's settings arrive with
 * each request instead of from a preference store, and take effect in extensions already loaded.
 */
class NetworkHelper(private val context: Context) {

    val cookieJar = AndroidCookieJar()

    /** Settings › Advanced › User agent; null sends this device's own. */
    @Volatile
    var userAgent: String? = null

    /** Settings › Advanced › automatic Cloudflare checks. */
    @Volatile
    var solvesCloudflare: Boolean = true

    private val ownUserAgent by lazy { WebViewUtil.getDefaultUserAgent(context) }

    private val dns = SwitchableDns()

    val client: OkHttpClient by lazy {
        OkHttpClient.Builder()
            .cookieJar(cookieJar)
            .connectTimeout(30, TimeUnit.SECONDS)
            .readTimeout(30, TimeUnit.SECONDS)
            .callTimeout(2, TimeUnit.MINUTES)
            .cache(Cache(File(context.cacheDir, "extension_network"), 5L * 1024 * 1024))
            .dns(dns)
            .addInterceptor(UncaughtExceptionInterceptor())
            .addInterceptor(UserAgentInterceptor(::defaultUserAgentProvider))
            .addInterceptor(
                CloudflareInterceptor(context, cookieJar, { solvesCloudflare }, ::defaultUserAgentProvider),
            )
            .build()
    }

    /**
     * @deprecated Since extension-lib 1.5
     */
    @Deprecated("The regular client handles Cloudflare by default")
    @Suppress("UNUSED")
    val cloudflareClient: OkHttpClient get() = client

    fun defaultUserAgentProvider(): String = userAgent?.trim()?.ifEmpty { null } ?: ownUserAgent

    fun useDnsOverHttps(url: String?) = dns.use(url)
}

/**
 * Resolves hosts through the DNS over HTTPS server Kuchie chose, or the network's own. Extensions
 * keep the client they were built with, so the choice is made per lookup rather than per client.
 */
private class SwitchableDns : Dns {

    @Volatile
    private var chosen: Pair<String, Dns>? = null

    // DnsOverHttps needs a client of its own: the shared one would ask it how to reach itself.
    private val bootstrap by lazy { OkHttpClient() }

    @Synchronized
    fun use(url: String?) {
        if (url == chosen?.first) return
        val servers = SERVERS[url]
        chosen = if (url == null || servers == null) {
            null
        } else {
            url to DnsOverHttps.Builder()
                .client(bootstrap)
                .url(url.toHttpUrl())
                .bootstrapDnsHosts(servers.map(InetAddress::getByName))
                .build()
        }
    }

    override fun lookup(hostname: String): List<InetAddress> {
        val resolver = chosen?.second
        // Only the home network knows its own names (a Komga at nas.local).
        val local = '.' !in hostname || LOCAL_SUFFIXES.any(hostname::endsWith)
        return if (resolver == null || local) Dns.SYSTEM.lookup(hostname) else resolver.lookup(hostname)
    }

    private companion object {
        val LOCAL_SUFFIXES = listOf(".local", ".lan", ".home", ".internal", ".home.arpa")

        /** The resolvers Kuchie offers, with their own addresses to start from. */
        val SERVERS = mapOf(
            "https://cloudflare-dns.com/dns-query" to
                listOf("1.1.1.1", "1.0.0.1", "2606:4700:4700::1111", "2606:4700:4700::1001"),
            "https://dns.google/dns-query" to
                listOf("8.8.8.8", "8.8.4.4", "2001:4860:4860::8888", "2001:4860:4860::8844"),
            "https://dns-unfiltered.adguard.com/dns-query" to
                listOf("94.140.14.140", "94.140.14.141", "2a10:50c0::1:ff", "2a10:50c0::2:ff"),
            "https://dns.quad9.net/dns-query" to
                listOf("9.9.9.9", "149.112.112.112", "2620:fe::fe", "2620:fe::9"),
        )
    }
}
