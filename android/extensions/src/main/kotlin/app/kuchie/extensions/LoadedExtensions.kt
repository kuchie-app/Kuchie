package app.kuchie.extensions

import android.content.Context
import android.content.pm.PackageManager
import android.util.Log
import eu.kanade.tachiyomi.source.Source
import eu.kanade.tachiyomi.source.SourceFactory
import eu.kanade.tachiyomi.source.online.HttpSource
import mihon.data.dalvik.DelegateLastClassLoaderCompat
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.security.MessageDigest
import java.util.UUID
import java.util.concurrent.Semaphore
import java.util.concurrent.TimeUnit

/** An extension whose code is in memory. */
internal class LoadedExtension(val packageName: String, private val entries: List<Any>) {

    @Volatile
    var sources: List<Source> = create(emptyList())
        private set

    /**
     * Asks factories again, since a setting can add, rename or move their sources. A source that
     * is still the same keeps its instance, and with it its rate limit and session.
     */
    @Synchronized
    fun refresh(): List<Source> {
        if (entries.any { it is SourceFactory }) sources = create(sources)
        return sources
    }

    /** The source with this id. An extension with one source serves any id, like an old one. */
    fun source(id: String?): Source {
        fun List<Source>.pick() = singleOrNull() ?: firstOrNull { it.id.toString() == id }
        return sources.pick() ?: refresh().pick()
            ?: throw IllegalArgumentException("The extension no longer has this source")
    }

    private fun create(current: List<Source>): List<Source> = entries.flatMap { entry ->
        when (entry) {
            is Source -> listOf(entry)
            is SourceFactory -> entry.createSources().map { new ->
                current.firstOrNull { it.isSameAs(new) } ?: new
            }
            else -> throw IllegalStateException("Unknown source class: ${entry.javaClass.name}")
        }
    }

    private fun Source.isSameAs(other: Source) = javaClass == other.javaClass &&
        id == other.id && name == other.name &&
        (this as? HttpSource)?.baseUrl == (other as? HttpSource)?.baseUrl
}

/** Extensions by the SHA-256 of their APK: on disk between launches, in memory once used. */
internal class LoadedExtensions(private val context: Context, small: Boolean) {

    // Android 14 refuses writable code. The code cache is private, never backed up, and emptied by
    // Android on updates; the app sends an APK again when it is missing.
    private val folder = File(context.codeCacheDir, "extensions")

    private val limit = if (small) 24 else 96
    private val loaded = object : LinkedHashMap<String, LoadedExtension>(16, 0.75f, true) {
        override fun removeEldestEntry(eldest: Map.Entry<String, LoadedExtension>) = size > limit
    }

    // Opening many at once (an update check of the whole library) starves the rest of the app.
    private val turns = Semaphore(if (small) 1 else 2)
    private val locks = Array(16) { Any() }

    /** The extension, or null when its APK has to be sent first. */
    fun get(id: String): LoadedExtension? {
        cached(id)?.let { return it }
        return synchronized(locks[id.hashCode().and(15)]) {
            cached(id) ?: file(id).takeIf(File::isFile)?.let { load(id, it) }
        }
    }

    /** Stores an APK, which must have the SHA-256 it is named by. */
    fun save(id: String, apk: InputStream, length: Long) {
        require(length in 1..MAX_APK_BYTES) { "The extension APK has an invalid size" }
        folder.mkdirs()
        val part = File(folder, "${UUID.randomUUID()}.part")
        try {
            val digest = MessageDigest.getInstance("SHA-256")
            part.outputStream().use { out ->
                val buffer = ByteArray(64 * 1024)
                var left = length
                while (left > 0) {
                    val read = apk.read(buffer, 0, minOf(left, buffer.size.toLong()).toInt())
                    if (read < 0) throw IOException("The extension APK is incomplete")
                    digest.update(buffer, 0, read)
                    out.write(buffer, 0, read)
                    left -= read
                }
            }
            check(digest.digest().toHex() == id) { "The extension APK does not match its checksum" }
            part.setReadOnly()
            if (!part.renameTo(file(id))) throw IOException("The extension APK could not be stored")
        } finally {
            part.delete()
        }
    }

    /** Drops APKs of extensions that were removed or updated long ago. */
    fun prune() {
        val oldest = System.currentTimeMillis() - TimeUnit.DAYS.toMillis(KEEP_DAYS)
        folder.listFiles().orEmpty()
            .filter { it.isFile && it.lastModified() < oldest }
            .forEach { delete(it.nameWithoutExtension) }
    }

    private fun cached(id: String) = synchronized(loaded) { loaded[id] }

    private fun file(id: String) = File(folder, "$id.apk")

    private fun delete(id: String) {
        folder.walkBottomUp().filter { it.isFile && it.name.startsWith(id) }.forEach { it.delete() }
    }

    private fun load(id: String, apk: File): LoadedExtension {
        turns.acquireUninterruptibly()
        val extension = try {
            open(apk)
        } finally {
            turns.release()
        }
        apk.setLastModified(System.currentTimeMillis())
        val replaced = synchronized(loaded) {
            val old = loaded.entries.filter { it.value.packageName == extension.packageName }.map { it.key }
            old.forEach(loaded::remove)
            loaded[id] = extension
            old
        }
        replaced.forEach(::delete)
        return extension
    }

    private fun open(apk: File): LoadedExtension {
        val info = context.packageManager.getPackageArchiveInfo(apk.path, PackageManager.GET_META_DATA)
        val classes = info?.applicationInfo?.metaData?.getString("tachiyomi.extension.class")
        if (info == null || classes.isNullOrBlank()) {
            throw IllegalArgumentException("The APK is not a Mihon extension")
        }
        val loader = DelegateLastClassLoaderCompat(apk.path, null, context.classLoader)
        val entries = classes.split(';').map(String::trim).filter(String::isNotEmpty).map { name ->
            val full = if (name.startsWith('.')) info.packageName + name else name
            try {
                Class.forName(full, false, loader).getDeclaredConstructor().newInstance()
            } catch (error: Throwable) {
                Log.e(TAG, "Could not load ${info.packageName}", error)
                throw (error as? java.lang.reflect.InvocationTargetException)?.targetException ?: error
            }
        }
        return LoadedExtension(info.packageName, entries)
    }

    private companion object {
        const val MAX_APK_BYTES = 32L * 1024 * 1024
        const val KEEP_DAYS = 30L
    }
}

internal const val TAG = "KuchieExtensions"

private const val HEX = "0123456789abcdef"

internal fun ByteArray.toHex() = buildString(size * 2) {
    for (byte in this@toHex) {
        append(HEX[byte.toInt().shr(4).and(15)])
        append(HEX[byte.toInt().and(15)])
    }
}
