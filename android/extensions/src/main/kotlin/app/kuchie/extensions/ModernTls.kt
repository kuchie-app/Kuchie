package app.kuchie.extensions

import android.os.Build
import android.util.Log
import org.conscrypt.Conscrypt
import java.security.Security

/**
 * TLS 1.3 for Android 7 to 9, whose own TLS stops at 1.2: sources that accept nothing older, such
 * as MangaDex, answer those phones with "Handshake failed". Newer Android never loads the library.
 */
internal object ModernTls {

    private val installed by lazy {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) return@lazy
        try {
            Security.insertProviderAt(Conscrypt.newProvider(), 1)
        } catch (error: LinkageError) {
            // The phone's own TLS still reaches most sources.
            Log.w(TAG, "TLS 1.3 is not available", error)
        }
    }

    /** Before the first connection: a client keeps the TLS it was built with. */
    fun install() = installed
}
