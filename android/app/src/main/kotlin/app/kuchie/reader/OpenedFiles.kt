package app.kuchie.reader

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import androidx.core.content.IntentCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/**
 * Files other apps open in Kuchie or share with it. The sender's address stops working when it
 * likes, so each is copied first; importing moves the copy into the library.
 */
class OpenedFiles(private val activity: Activity) {

    private val worker = Executors.newSingleThreadExecutor { Thread(it, "kuchie-opened") }
    private val main = Handler(Looper.getMainLooper())
    private val waiting = mutableListOf<Uri>()
    private var channel: MethodChannel? = null

    fun register(messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, "kuchie/opened").apply {
            setMethodCallHandler { call, result ->
                if (call.method == "take") take(result) else result.notImplemented()
            }
        }
    }

    fun dispose() {
        channel?.setMethodCallHandler(null)
        channel = null
        worker.shutdown()
    }

    /** Whether [intent] brought files, which then aren't links to follow. */
    fun receive(intent: Intent?): Boolean {
        if (intent == null || intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return false
        val files = when (intent.action) {
            Intent.ACTION_VIEW -> listOfNotNull(intent.data)
            Intent.ACTION_SEND ->
                listOfNotNull(IntentCompat.getParcelableExtra(intent, Intent.EXTRA_STREAM, Uri::class.java))
            Intent.ACTION_SEND_MULTIPLE ->
                IntentCompat.getParcelableArrayListExtra(intent, Intent.EXTRA_STREAM, Uri::class.java).orEmpty()
            else -> emptyList()
            // Only what another app's provider hands over: the rest could name Kuchie's own data. An
            // address may put a user's number and an @ before the provider.
        }.filter { it.scheme == "content" && !it.authority.orEmpty().substringAfterLast('@').startsWith(activity.packageName) }
        if (files.isEmpty()) return false
        waiting += files
        channel?.invokeMethod("arrived", null)
        return true
    }

    private fun take(result: MethodChannel.Result) {
        val files = waiting.toList()
        waiting.clear()
        if (files.isEmpty()) return result.success(emptyList<String>())
        val folder = File(activity.cacheDir, "opened/${System.nanoTime()}")
        worker.execute {
            val copies = files.mapIndexed { index, file -> copy(file, File(folder, "$index")) }
            main.post { result.success(copies) }
        }
    }

    /** The path of the copy; one that couldn't be read stays empty, which importing then reports. */
    private fun copy(source: Uri, folder: File): String {
        val target = File(folder, nameOf(source))
        folder.mkdirs()
        try {
            activity.contentResolver.openInputStream(source)?.use { input ->
                target.outputStream().use(input::copyTo)
            }
        } catch (_: Exception) {
            runCatching { target.writeBytes(ByteArray(0)) }
        }
        return target.path
    }

    private fun nameOf(source: Uri): String {
        val shown = runCatching {
            activity.contentResolver.query(source, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
                if (it.moveToFirst()) it.getString(0) else null
            }
        }.getOrNull()
        // A name with folders in it would leave the copy's own.
        return (shown ?: source.lastPathSegment).orEmpty().substringAfterLast('/')
            .filterNot { it.isISOControl() }.takeLast(120).ifBlank { "file" }
            .takeUnless { it == "." || it == ".." } ?: "file"
    }
}
