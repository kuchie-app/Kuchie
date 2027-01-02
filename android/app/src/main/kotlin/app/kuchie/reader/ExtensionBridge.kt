package app.kuchie.reader

import android.content.Context
import app.kuchie.extensions.ExtensionHost
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Starts the extension host for lib/.../local_mihon_runtime.dart. */
object ExtensionBridge {
    fun register(context: Context, messenger: BinaryMessenger) {
        MethodChannel(messenger, "m_extension_server").setMethodCallHandler { call, result ->
            when (call.method) {
                "startServer" -> result.answer("extension_runtime_failed") {
                    val address = ExtensionHost.start(context)
                    mapOf("port" to address.port, "token" to address.token)
                }
                "stopServer" -> result.answer("extension_runtime_failed") {
                    ExtensionHost.stop()
                    null
                }
                else -> result.notImplemented()
            }
        }
    }
}
