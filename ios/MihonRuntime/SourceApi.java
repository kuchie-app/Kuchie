package io.kuchie.runtime;

import android.app.Application;
import android.content.Context;
import android.content.SharedPreferences;
import eu.kanade.tachiyomi.network.interceptor.RateLimitInterceptorKt;
import eu.kanade.tachiyomi.network.interceptor.SpecificHostRateLimitInterceptorKt;
import eu.kanade.tachiyomi.source.ConfigurableSource;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.util.List;
import java.util.Locale;
import java.util.concurrent.TimeUnit;
import okhttp3.HttpUrl;
import okhttp3.OkHttpClient;
import uy.kohesive.injekt.InjektKt;

/**
 * The methods of extensions-lib 1.5 that the server's copy of Mihon's source
 * API lacks. An extension that called one failed with a NoSuchMethodError.
 * BytecodeOverlay adds them to the server's classes and sends them here; they
 * do what Mihon's do.
 */
public final class SourceApi {
    private SourceApi() {}

    /** The preferences the server reads and writes a source's settings in. */
    public static SharedPreferences getSourcePreferences(ConfigurableSource source) {
        Application application = InjektKt.getInjekt().getInstance(Application.class);
        return application.getSharedPreferences("source_" + source.getId(), Context.MODE_PRIVATE);
    }

    /** The ID a source gets from its name, for extensions that keep an older one. */
    public static long generateId(String name, String lang, int versionId) {
        String key = name.toLowerCase(Locale.ROOT) + "/" + lang + "/" + versionId;
        try {
            byte[] hash = MessageDigest.getInstance("MD5").digest(key.getBytes(StandardCharsets.UTF_8));
            return ByteBuffer.wrap(hash).getLong() & Long.MAX_VALUE;
        } catch (NoSuchAlgorithmException error) {
            throw new IllegalStateException(error);
        }
    }

    /** The image types the reader shows. */
    public static List<String> getSupportedImageMimeTypes() {
        return List.of("image/jpeg", "image/png", "image/webp", "image/gif", "image/avif");
    }

    /** As in Mihon, an address without a host limits every request. */
    public static OkHttpClient.Builder rateLimitHost(
            OkHttpClient.Builder client, String url, int permits, long millis) {
        HttpUrl host = HttpUrl.parse(url);
        return host == null
                ? RateLimitInterceptorKt.rateLimit(client, permits, millis, TimeUnit.MILLISECONDS)
                : SpecificHostRateLimitInterceptorKt.rateLimitHost(
                        client, host, permits, millis, TimeUnit.MILLISECONDS);
    }

    /** Kotlin's call with arguments left out: bit 4 is the period, one second by default. */
    public static OkHttpClient.Builder rateLimitHost(OkHttpClient.Builder client, String url,
            int permits, long millis, int omitted, Object marker) {
        return rateLimitHost(client, url, permits, (omitted & 4) == 0 ? millis : 1000);
    }
}
