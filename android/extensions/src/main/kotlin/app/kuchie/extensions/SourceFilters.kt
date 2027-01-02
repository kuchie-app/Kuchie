package app.kuchie.extensions

import eu.kanade.tachiyomi.source.model.Filter
import eu.kanade.tachiyomi.source.model.FilterList
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/** A source's search filters as the app reads them, and the reader's choices back. */
internal object SourceFilters {

    fun toJson(filters: List<Filter<*>>): JsonArray = JsonArray(filters.map(::toJson))

    private fun toJson(filter: Filter<*>): JsonObject = buildJsonObject {
        put("name", filter.name)
        when (filter) {
            is Filter.Header, is Filter.Separator -> put("state", 0)
            is Filter.Select<*> -> {
                put("state", filter.state)
                put("values", JsonArray(filter.values.map { JsonPrimitive(it.toString()) }))
            }
            is Filter.Text -> put("state", filter.state)
            is Filter.CheckBox -> put("state", filter.state)
            is Filter.TriState -> put("state", filter.state)
            is Filter.Sort -> {
                val chosen = filter.state
                put(
                    "state",
                    if (chosen == null) {
                        JsonNull
                    } else {
                        buildJsonObject {
                            put("index", chosen.index)
                            put("ascending", chosen.ascending)
                        }
                    },
                )
                put("values", JsonArray(filter.values.map(::JsonPrimitive)))
            }
            is Filter.Group<*> -> put("state", toJson(filter.state.filterIsInstance<Filter<*>>()))
        }
    }

    /** Applies [changes], matched by filter name, to the source's own [filters]. */
    fun apply(filters: FilterList, changes: List<JsonObject>): FilterList {
        val byName = changes.associateByFirst { it.text("name") }
        for (filter in filters) {
            val change = byName[filter.name] ?: continue
            when (filter) {
                is Filter.CheckBox -> change.objects("stateList").firstOrNull()?.let { set(filter, it) }
                is Filter.Sort -> (change["stateSort"] as? JsonObject)?.let { sort ->
                    val index = sort.int("index")
                    val ascending = sort.boolean("ascending")
                    if (index != null && ascending != null) {
                        filter.state = Filter.Sort.Selection(index, ascending)
                    }
                }
                is Filter.Group<*> -> {
                    val children = change.objects("stateList").associateByFirst { it.text("name") }
                    for (child in filter.state.filterIsInstance<Filter<*>>()) {
                        children[child.name]?.let { set(child, it) }
                    }
                }
                else -> set(filter, change)
            }
        }
        return filters
    }

    private fun set(filter: Filter<*>, change: JsonObject) {
        when (filter) {
            is Filter.Select<*> -> change.int("stateInt")?.let { filter.state = it }
            is Filter.TriState -> change.int("stateInt")?.let { filter.state = it }
            is Filter.Text -> change.text("stateString")?.let { filter.state = it }
            is Filter.CheckBox -> change.boolean("stateBoolean")?.let { filter.state = it }
            else -> Unit
        }
    }

    /** Names can repeat; the first one counts, as in the iPhone runtime. */
    private inline fun <K, V> List<V>.associateByFirst(key: (V) -> K): Map<K, V> = asReversed().associateBy(key)
}

internal fun JsonObject.text(key: String): String? = (this[key] as? JsonPrimitive)?.takeIf { it.isString }?.content

internal fun JsonObject.int(key: String): Int? = (this[key] as? JsonPrimitive)?.content?.toIntOrNull()

internal fun JsonObject.boolean(key: String): Boolean? =
    (this[key] as? JsonPrimitive)?.content?.toBooleanStrictOrNull()

internal fun JsonObject.objects(key: String): List<JsonObject> =
    (this[key] as? JsonArray)?.filterIsInstance<JsonObject>().orEmpty()

internal fun JsonElement?.strings(): List<String> =
    (this as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.content }.orEmpty()
