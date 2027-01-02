package app.kuchie.extensions

import android.util.Log
import eu.kanade.tachiyomi.network.HttpException
import eu.kanade.tachiyomi.network.NetworkHelper
import fi.iki.elonen.NanoHTTPD
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import java.io.IOException
import java.security.MessageDigest
import kotlin.concurrent.thread

/** The loopback listener. Only this app knows its token, and every request but images needs it. */
internal class RuntimeServer(
    token: String,
    private val network: NetworkHelper,
    private val extensions: LoadedExtensions,
    private val images: ImageProxy,
    private val calls: SourceCalls,
) : NanoHTTPD("127.0.0.1", 0) {

    private val token = token.toByteArray()

    fun open() {
        // Longer than the app keeps an idle connection, so it never writes to one just closed.
        start(60_000, true)
        thread(name = "extension-prune", isDaemon = true, priority = Thread.MIN_PRIORITY) {
            runCatching(extensions::prune)
        }
    }

    // Loopback has no bandwidth to save.
    override fun useGzipWhenAccepted(response: Response) = false

    override fun serve(session: IHTTPSession): Response = try {
        route(session)
    } catch (error: Throwable) {
        // An extension built for another app version fails with a LinkageError, not an Exception.
        if (error is VirtualMachineError && error !is OutOfMemoryError) throw error
        // An upload refused halfway leaves the rest of it on the connection.
        failure(error).apply { if (session.method == Method.PUT) closeConnection(true) }
    }

    private fun route(session: IHTTPSession): Response {
        val path = session.uri
        if (session.method == Method.GET && path.startsWith("/image/")) {
            return images.serve(path.removePrefix("/image/")) ?: status(Response.Status.NOT_FOUND)
        }
        val sent = session.headers["x-kuchie-runtime-token"].orEmpty().toByteArray()
        if (!MessageDigest.isEqual(sent, token)) {
            return status(Response.Status.UNAUTHORIZED).apply { closeConnection(true) }
        }
        return when {
            session.method == Method.GET && path == "/capabilities" -> json(CAPABILITIES)
            session.method == Method.DELETE && path == "/cookies" -> {
                network.cookieJar.removeAll()
                status(Response.Status.NO_CONTENT)
            }
            session.method == Method.PUT && path.startsWith("/extension/") -> {
                val id = path.removePrefix("/extension/")
                require(ID.matches(id)) { "Invalid extension id" }
                extensions.save(id, session.inputStream, session.length())
                status(Response.Status.NO_CONTENT)
            }
            session.method == Method.POST && path == "/dalvik" -> call(session)
            else -> status(Response.Status.NOT_FOUND).apply { closeConnection(true) }
        }
    }

    private fun call(session: IHTTPSession): Response {
        val body = Json.parseToJsonElement(session.readBody()) as JsonObject
        // Extensions build their headers once, on load, so the settings go first.
        network.userAgent = session.headers["user-agent"]?.takeUnless { it.startsWith("Dart/") }
        network.solvesCloudflare = session.headers["kuchie-cloudflare"] != "off"
        network.useDnsOverHttps(session.headers["kuchie-dns"]?.takeUnless { it == "off" })

        val id = body.text("extensionId").orEmpty()
        require(ID.matches(id)) { "Invalid extension id" }
        val extension = extensions.get(id)
            ?: return error(Response.Status.CONFLICT, 409, "The extension is not loaded")
        return json(calls.run(extension, body))
    }

    private fun IHTTPSession.length() = headers["content-length"]?.toLongOrNull() ?: 0

    private fun IHTTPSession.readBody(): String {
        val length = length()
        if (length !in 1..MAX_BODY_BYTES) throw IOException("Invalid request body")
        val bytes = ByteArray(length.toInt())
        var offset = 0
        while (offset < bytes.size) {
            val read = inputStream.read(bytes, offset, bytes.size - offset)
            if (read < 0) throw IOException("Incomplete request body")
            offset += read
        }
        return bytes.decodeToString()
    }

    private fun failure(error: Throwable): Response {
        Log.w(TAG, "Request failed", error)
        val message = error.message?.takeIf(String::isNotBlank) ?: error.javaClass.simpleName
        if (error !is HttpException) return error(Response.Status.INTERNAL_ERROR, 500, message)
        val status = when (error.code) {
            400 -> Response.Status.BAD_REQUEST
            401 -> Response.Status.UNAUTHORIZED
            403 -> Response.Status.FORBIDDEN
            404 -> Response.Status.NOT_FOUND
            else -> Response.Status.INTERNAL_ERROR
        }
        return error(status, error.code, message)
    }

    private fun error(status: Response.Status, code: Int, message: String) = json(
        buildJsonObject {
            put("error", message)
            put("code", code)
        },
        status,
    )

    private fun json(value: JsonElement, status: Response.Status = Response.Status.OK): Response {
        val bytes = value.toString().toByteArray()
        return newFixedLengthResponse(
            status,
            "application/json; charset=utf-8",
            bytes.inputStream(),
            bytes.size.toLong(),
        )
    }

    private fun status(status: Response.Status) =
        newFixedLengthResponse(status, MIME_PLAINTEXT, ByteArray(0).inputStream(), 0)

    private companion object {
        const val MAX_BODY_BYTES = 8L * 1024 * 1024
        val ID = Regex("[0-9a-f]{64}")
        val CAPABILITIES = buildJsonObject {
            put("extensionInfo", true)
            put("extensionHandles", true)
            put("extensionUpload", true)
            put("imageProxy", true)
            put("clearCookies", true)
        }
    }
}
