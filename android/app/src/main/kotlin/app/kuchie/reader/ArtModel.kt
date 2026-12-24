package app.kuchie.reader

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import android.content.Context
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import java.security.MessageDigest
import java.util.concurrent.CancellationException
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min

private const val SIDE = PageCleaner.WINDOW
private const val PLANE = SIDE * SIDE

/**
 * The models that redraw art behind text: MI-GAN (small, any device) and LaMa (neater, needs
 * memory). The same ones as on iPhone, turned into ONNX by tool/clean_model/to_onnx.py. Only
 * PageCleanBridge's art thread opens, runs and deletes them.
 */
class ArtModel(context: Context) {
    // Not in backups: the reader downloads it again.
    private val directory = File(context.noBackupFilesDir, "clean-translation")
    private var open: Pair<String, OrtSession>? = null

    /** One download; stopping it leaves a later one alone, even one that still waits its turn. */
    class Download {
        @Volatile
        internal var connection: HttpURLConnection? = null

        @Volatile
        internal var cancelled = false

        fun cancel() {
            cancelled = true
            // Not on the main thread: closing a secure connection writes to it.
            connection?.let { Thread(it::disconnect).start() }
        }
    }

    private fun file(id: String) = File(directory, if (id == "lama") "LaMa.onnx" else "MIGAN.onnx")

    fun isHere(id: String) = file(id).exists()

    fun session(id: String): OrtSession? {
        open?.let { (name, session) -> if (name == id) return session }
        release()
        val file = file(id).takeIf(File::exists) ?: return null
        val options = OrtSession.SessionOptions().apply {
            setIntraOpNumThreads((Runtime.getRuntime().availableProcessors() / 2).coerceIn(1, 4))
            // A page is redrawn now and then: memory goes back after it rather than being kept, and
            // weights stay as small as in the file. That halves what LaMa takes, at the same speed.
            setCPUArenaAllocator(false)
            setMemoryPatternOptimization(false)
            addConfigEntry("optimization.disable_specified_optimizers", "ConstantFolding")
            // The level above fails on MI-GAN without the constants folded, and gains nothing here.
            setOptimizationLevel(OrtSession.SessionOptions.OptLevel.EXTENDED_OPT)
        }
        return options.use { OrtEnvironment.getEnvironment().createSession(file.path, it) }
            .also { open = id to it }
    }

    fun release() {
        open?.second?.close()
        open = null
    }

    fun delete(id: String) {
        if (open?.first == id) release()
        file(id).delete()
    }

    /** Downloads the model and checks it against [sha256]; [progress] hears each whole percent. */
    fun fetch(
        download: Download,
        id: String,
        url: String,
        sha256: String,
        size: Long,
        progress: (Int) -> Unit,
    ) {
        if (download.cancelled) throw CancellationException()
        directory.mkdirs()
        val part = File(directory, "$id.part")
        val connection = (URL(url).openConnection() as HttpURLConnection).apply {
            connectTimeout = 30_000
            readTimeout = 30_000
        }
        download.connection = connection
        try {
            if (connection.responseCode != HttpURLConnection.HTTP_OK) {
                throw IOException("The server answered ${connection.responseCode}")
            }
            val total = connection.contentLength.toLong().takeIf { it > 0 } ?: size
            val digest = MessageDigest.getInstance("SHA-256")
            var received = 0L
            var sent = -1
            connection.inputStream.use { input ->
                part.outputStream().use { output ->
                    val buffer = ByteArray(1 shl 16)
                    while (true) {
                        val count = input.read(buffer)
                        if (count < 0) break
                        if (download.cancelled) throw CancellationException()
                        output.write(buffer, 0, count)
                        digest.update(buffer, 0, count)
                        received += count
                        val percent = if (total > 0) min(100, received * 100 / total).toInt() else 0
                        if (percent != sent) {
                            sent = percent
                            progress(percent)
                        }
                    }
                }
            }
            val got = digest.digest().joinToString("") { "%02x".format(it) }
            if (!got.equals(sha256, ignoreCase = true)) throw IOException("checksum")
            if (download.cancelled) throw CancellationException()
            if (!part.renameTo(file(id))) throw IOException("Cannot keep the model")
        } catch (error: IOException) {
            // Closing the connection is what ends a read that waits.
            throw if (download.cancelled) CancellationException() else error
        } finally {
            download.connection = null
            connection.disconnect()
            part.delete()
        }
    }
}

/** Runs a session on the pixels of one window. */
class SessionRedraw(private val session: OrtSession) : (FloatBuffer, FloatBuffer) -> FloatBuffer {
    override fun invoke(image: FloatBuffer, hole: FloatBuffer): FloatBuffer {
        val environment = OrtEnvironment.getEnvironment()
        return OnnxTensor.createTensor(environment, image, longArrayOf(1, 3, SIDE.toLong(), SIDE.toLong())).use { page ->
            OnnxTensor.createTensor(environment, hole, longArrayOf(1, 1, SIDE.toLong(), SIDE.toLong())).use { mask ->
                session.run(mapOf("image" to page, "mask" to mask)).use { (it[0] as OnnxTensor).floatBuffer }
            }
        }
    }
}

/**
 * Hands a window (scaled to 512 when smaller) to [run] and copies the redrawn pixels under the
 * mask back into the page. The same steps as `redraw` in ios/Runner/PageCleanBridge.swift.
 */
class WindowRedrawer(
    page: PageImage,
    override val maxWindows: Int,
    private val run: (image: FloatBuffer, hole: FloatBuffer) -> FloatBuffer,
) : ArtRedrawer {
    // Asked before anything is redrawn.
    private val gray = PageCleaner.isGray(page)
    private val image = floats(PLANE * 3)
    private val hole = floats(PLANE)

    private fun floats(count: Int) =
        ByteBuffer.allocateDirect(count * 4).order(ByteOrder.nativeOrder()).asFloatBuffer()

    override fun redraw(page: PageImage, window: Box, mask: ByteArray): Boolean {
        val sx = window.w.toDouble() / SIDE
        val sy = window.h.toDouble() / SIDE
        for (y in 0 until SIDE) {
            val row = (window.y0 + min(window.h - 1, (y * sy).toInt())) * page.width
            for (x in 0 until SIDE) {
                val from = row + window.x0 + min(window.w - 1, (x * sx).toInt())
                val i = y * SIDE + x
                image.put(i, page.red(from).toFloat())
                image.put(PLANE + i, page.green(from).toFloat())
                image.put(PLANE * 2 + i, page.blue(from).toFloat())
                hole.put(i, if (mask[from].toInt() == 1) 0f else 255f)
            }
        }
        val drawn = run(image, hole)
        val colour = FloatArray(3)
        for (y in window.y0 until window.y1) {
            // Bilinear from the 512 result back to the window's pixels.
            val fy = ((y - window.y0 + .5) / sy - .5).coerceIn(0.0, SIDE - 1.0)
            val y0 = floor(fy).toInt()
            val y1 = min(SIDE - 1, y0 + 1)
            val ty = (fy - y0).toFloat()
            for (x in window.x0 until window.x1) {
                val at = y * page.width + x
                if (mask[at].toInt() != 1) continue
                val fx = ((x - window.x0 + .5) / sx - .5).coerceIn(0.0, SIDE - 1.0)
                val x0 = floor(fx).toInt()
                val x1 = min(SIDE - 1, x0 + 1)
                val tx = (fx - x0).toFloat()
                for (c in 0 until 3) {
                    fun read(row: Int, column: Int) = drawn.get(c * PLANE + row * SIDE + column)
                    val a = read(y0, x0) * (1 - tx) + read(y0, x1) * tx
                    val b = read(y1, x0) * (1 - tx) + read(y1, x1) * tx
                    colour[c] = a * (1 - ty) + b * ty
                }
                if (gray) colour.fill(colour[0] * .299f + colour[1] * .587f + colour[2] * .114f)
                page.set(at, byte(colour[0]), byte(colour[1]), byte(colour[2]))
                mask[at] = 0
            }
        }
        return true
    }

    private fun byte(value: Float) = floor(max(0f, value) + .5f).toInt().coerceAtMost(255)
}
