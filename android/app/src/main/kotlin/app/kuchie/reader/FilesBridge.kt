package app.kuchie.reader

import android.graphics.Bitmap
import android.graphics.Color
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.system.ErrnoException
import android.system.OsConstants
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.legere.pdfiumandroid.PdfDocument
import io.legere.pdfiumandroid.PdfiumCore
import io.legere.pdfiumandroid.api.PdfPasswordException
import java.io.File
import java.io.IOException
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.Charset
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sqrt

/**
 * What importing files needs from the system: the pages of a PDF as pictures, and text in
 * encodings from before UTF-8. PDFium comes with the app: Android's own PDF reader opens no
 * locked file before Android 15.
 */
class FilesBridge {

    // PDFs are drawn one page at a time, so a weak device never holds two.
    private val pdfWorker = Executors.newSingleThreadExecutor { Thread(it, "kuchie-pdf") }
    private val main = Handler(Looper.getMainLooper())
    private val pdfium by lazy { PdfiumCore() }
    private var open: OpenPdf? = null
    private val closeIdle = Runnable { if (!pdfWorker.isShutdown) pdfWorker.execute(::close) }

    private class OpenPdf(val path: String, val password: String?, val document: PdfDocument)

    private class Failure(val code: String) : Exception(code)

    fun register(messenger: BinaryMessenger) {
        MethodChannel(messenger, "kuchie/files").setMethodCallHandler { call, result ->
            when (call.method) {
                "pdfPageCount" -> answer(result) { document(call).getPageCount() }
                "drawPdfPage" -> answer(result) { draw(call) }
                "decodeText" -> answer(result) { decode(call) }
                else -> result.notImplemented()
            }
        }
    }

    fun dispose() {
        main.removeCallbacks(closeIdle)
        pdfWorker.execute(::close)
        pdfWorker.shutdown()
    }

    private fun answer(result: MethodChannel.Result, work: () -> Any?) = pdfWorker.execute {
        val outcome = runCatching(work)
        main.post {
            outcome.fold(result::success) { result.error((it as? Failure)?.code ?: "damaged", it.message, null) }
        }
    }

    private fun close() {
        open?.document?.close()
        open = null
    }

    /** The document stays open while its pages are read, and closes when nothing was asked of it for a while. */
    private fun document(call: MethodCall): PdfDocument {
        val path = requireNotNull(call.argument<String>("path"))
        val password = call.argument<String>("password")
        main.removeCallbacks(closeIdle)
        main.postDelayed(closeIdle, 30_000)
        open?.let { if (it.path == path && it.password == password) return it.document }
        close()
        val file = ParcelFileDescriptor.open(File(path), ParcelFileDescriptor.MODE_READ_ONLY)
        val document = try {
            pdfium.newDocument(file, password)
        } catch (error: Throwable) {
            file.close()
            throw Failure(
                when {
                    hasShopLock(path) -> "drm"
                    error is PdfPasswordException -> "password"
                    else -> "damaged"
                },
            )
        }
        open = OpenPdf(path, password, document)
        return document
    }

    /** A PDF sold with a lock of its own names the lock near its end. */
    private fun hasShopLock(path: String): Boolean = RandomAccessFile(path, "r").use { file ->
        val tail = ByteArray(min(file.length(), 65_536L).toInt())
        file.seek(file.length() - tail.size)
        file.readFully(tail)
        val text = String(tail, Charsets.ISO_8859_1)
        listOf("/EBX_HANDLER", "/ADEPT", "/FOPN_fLock").any(text::contains)
    }

    private fun draw(call: MethodCall): Boolean {
        val target = File(requireNotNull(call.argument<String>("target")))
        val maxWidth = requireNotNull(call.argument<Int>("maxWidth"))
        val page = document(call).openPage(requireNotNull(call.argument<Int>("page")))
            ?: throw Failure("damaged")
        page.use {
            val pageWidth = max(page.getPageWidthPoint(), 1).toDouble()
            val pageHeight = max(page.getPageHeightPoint(), 1).toDouble()
            // No page takes more than 16 million pixels, however long it is.
            val scale = min(maxWidth / pageWidth, sqrt(16_000_000 / (pageWidth * pageHeight)))
            val width = max((pageWidth * scale).roundToInt(), 1)
            val height = max((pageHeight * scale).roundToInt(), 1)
            val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            try {
                bitmap.eraseColor(Color.WHITE)
                page.renderPageBitmap(bitmap, 0, 0, width, height, renderAnnot = true)
                // Written beside the target first: the reader takes a file for a page as soon as it is there.
                val partial = File("${target.path}.part")
                partial.outputStream().use { bitmap.compress(Bitmap.CompressFormat.JPEG, 90, it) }
                if (!partial.renameTo(target)) throw IOException("rename")
            } catch (error: IOException) {
                val full = (error.cause as? ErrnoException)?.errno == OsConstants.ENOSPC
                throw Failure(if (full) "storageFull" else "damaged")
            } finally {
                bitmap.recycle()
            }
        }
        return true
    }

    private fun decode(call: MethodCall): String? {
        val bytes = requireNotNull(call.argument<ByteArray>("bytes"))
        val charset = runCatching { Charset.forName(requireNotNull(call.argument<String>("charset"))) }.getOrNull()
            ?: return null
        return try {
            // A new decoder stops at bytes that mean nothing in this encoding.
            charset.newDecoder().decode(ByteBuffer.wrap(bytes)).toString()
        } catch (_: CharacterCodingException) {
            null
        }
    }
}
