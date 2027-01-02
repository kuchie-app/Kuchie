package app.kuchie.extensions

import android.app.ActivityManager
import android.app.Application
import android.content.Context
import android.util.Base64
import eu.kanade.tachiyomi.network.JavaScriptEngine
import eu.kanade.tachiyomi.network.NetworkHelper
import kotlinx.serialization.json.Json
import kotlinx.serialization.protobuf.ProtoBuf
import nl.adaptivity.xmlutil.serialization.XML
import uy.kohesive.injekt.Injekt
import uy.kohesive.injekt.api.addSingleton
import uy.kohesive.injekt.api.addSingletonFactory
import java.security.SecureRandom

/**
 * Runs Mihon extensions inside Kuchie and answers the app over loopback HTTP, with the contract
 * the iPhone runtime has (see lib/.../local_mihon_runtime.dart).
 */
object ExtensionHost {

    /** Where the app reaches the running host, and the token its requests carry. */
    data class Address(val port: Int, val token: String)

    private var running: Pair<RuntimeServer, Address>? = null
    private var provided: NetworkHelper? = null

    /** Starts the host, or returns the running one. Call it off the main thread. */
    @Synchronized
    fun start(context: Context): Address {
        running?.let { (server, address) ->
            if (server.isAlive) return address
            server.stop()
        }
        val app = context.applicationContext as Application
        val network = provided ?: provide(app).also { provided = it }
        val secret = ByteArray(32).also(SecureRandom()::nextBytes)
        val token = Base64.encodeToString(secret, Base64.URL_SAFE or Base64.NO_WRAP or Base64.NO_PADDING)
        val images = ImageProxy(network)
        val extensions = LoadedExtensions(app, isSmallDevice(app))
        val server = RuntimeServer(token, network, extensions, images, SourceCalls(network, images, app))
        server.open()
        images.port = server.listeningPort
        return Address(server.listeningPort, token).also { running = server to it }
    }

    @Synchronized
    fun stop() {
        running?.first?.stop()
        running = null
    }

    /** What extensions ask Injekt for; the same types Mihon exposes. */
    private fun provide(app: Application): NetworkHelper {
        ModernTls.install()
        val network = NetworkHelper(app)
        Injekt.addSingleton<Application>(app)
        Injekt.addSingleton<Context>(app)
        Injekt.addSingleton(network)
        Injekt.addSingletonFactory {
            Json {
                ignoreUnknownKeys = true
                explicitNulls = false
            }
        }
        Injekt.addSingletonFactory<ProtoBuf> { ProtoBuf }
        Injekt.addSingletonFactory {
            XML.v1 {
                policy { ignoreUnknownChildren() }
            }
        }
        Injekt.addSingletonFactory { JavaScriptEngine(app) }
        return network
    }

    private fun isSmallDevice(context: Context): Boolean {
        val manager = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val memory = ActivityManager.MemoryInfo().also(manager::getMemoryInfo)
        return manager.isLowRamDevice || memory.totalMem < 3L shl 30
    }
}
