package android.util

/** Android's own throws in these tests, which run without a phone. */
class LruCache<K : Any, V : Any>(@Suppress("UNUSED_PARAMETER") maxSize: Int) {
    private val entries = HashMap<K, V>()
    fun get(key: K): V? = entries[key]
    fun put(key: K, value: V): V? = entries.put(key, value)
}
