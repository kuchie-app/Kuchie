package app.kuchie.reader

import android.app.Activity
import android.content.ActivityNotFoundException
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.browser.customtabs.CustomTabsIntent
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Signs in to a tracker in the browser's own tab, which knows the reader's saved passwords. */
class WebSignInBridge(private val activity: Activity) {

    private var waiting: Pair<String, MethodChannel.Result>? = null
    private val handler = Handler(Looper.getMainLooper())

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, "kuchie/web_sign_in").setMethodCallHandler { call, result ->
            if (call.method != "start") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            finish(null)
            val url = Uri.parse(call.argument<String>("url").orEmpty())
            waiting = (call.argument<String>("scheme") ?: "kuchie") to result
            try {
                CustomTabsIntent.Builder().setShowTitle(true).build().launchUrl(activity, url)
            } catch (error: ActivityNotFoundException) {
                waiting = null
                result.error("no_browser", error.message, null)
            }
        }
    }

    /** True when [address] is the answer a sign-in waits for. */
    fun complete(address: Uri?): Boolean {
        val scheme = waiting?.first ?: return false
        if (address?.scheme != scheme) return false
        finish(address.toString())
        return true
    }

    fun onResume() {
        if (waiting == null) return
        // Back from the tab without an answer: it was closed. An answer arrives in onNewIntent
        // just before this, or, from some browsers, a moment after.
        handler.postDelayed({ finish(null) }, 1000)
    }

    private fun finish(answer: String?) {
        handler.removeCallbacksAndMessages(null)
        val result = waiting?.second ?: return
        waiting = null
        result.success(answer)
    }
}
