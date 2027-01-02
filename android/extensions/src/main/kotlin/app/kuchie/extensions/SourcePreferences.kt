package app.kuchie.extensions

import android.annotation.SuppressLint
import android.content.Context
import android.view.ContextThemeWrapper
import androidx.preference.CheckBoxPreference
import androidx.preference.EditTextPreference
import androidx.preference.ListPreference
import androidx.preference.MultiSelectListPreference
import androidx.preference.Preference
import androidx.preference.PreferenceGroup
import androidx.preference.PreferenceManager
import androidx.preference.PreferenceScreen
import androidx.preference.SwitchPreferenceCompat
import eu.kanade.tachiyomi.source.ConfigurableSource
import eu.kanade.tachiyomi.source.Source
import eu.kanade.tachiyomi.source.preferenceKey
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonObjectBuilder
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonObject

/**
 * An extension's settings. They live in Android's own preferences, where the extension reads them;
 * the app shows them with its own controls and keeps a copy for backups and Sync.
 */
internal class SourcePreferences(private val context: Context) {

    /** Fills in saved values this device's copy lacks, after a restore or a sync. */
    fun restore(source: Source, saved: List<JsonObject>, except: String?) {
        if (saved.isEmpty() || source !is ConfigurableSource) return
        val stored = context.getSharedPreferences(source.preferenceKey(), Context.MODE_PRIVATE)
        val missing = saved.filter { entry ->
            entry.text("key")?.let { it != except && !stored.contains(it) } == true
        }
        if (missing.isEmpty()) return
        val editor = stored.edit()
        for (entry in missing) {
            val key = entry.text("key") ?: continue
            when (val value = entry.value()) {
                is Boolean -> editor.putBoolean(key, value)
                is String -> editor.putString(key, value)
                is Set<*> -> editor.putStringSet(key, value.filterIsInstance<String>().toSet())
            }
        }
        editor.apply()
    }

    suspend fun read(source: Source): JsonArray = withContext(Dispatchers.Main) {
        describe(screen(source))
    }

    /** Changes one setting the way Android's settings screen does: the extension is asked first. */
    suspend fun change(source: Source, saved: List<JsonObject>, key: String?): JsonArray =
        withContext(Dispatchers.Main) {
            val screen = screen(source)
            val preference = key?.let { screen?.findPreference<Preference>(it) }
            val value = saved.firstOrNull { it.text("key") == key }?.value()
            if (preference != null && value != null && preference.callChangeListener(value)) {
                when (preference) {
                    is CheckBoxPreference -> preference.isChecked = value == true
                    is SwitchPreferenceCompat -> preference.isChecked = value == true
                    is EditTextPreference -> preference.text = value as? String
                    is ListPreference -> preference.value = value as? String
                    is MultiSelectListPreference ->
                        preference.values = (value as? Set<*>)?.filterIsInstance<String>()?.toSet().orEmpty()
                }
            }
            describe(screen)
        }

    // The manager's constructor is meant for the library, but a screen without a page to show it
    // on has no other way to one.
    @SuppressLint("RestrictedApi")
    private fun screen(source: Source): PreferenceScreen? {
        if (source !is ConfigurableSource) return null
        val themed = ContextThemeWrapper(context, androidx.preference.R.style.PreferenceThemeOverlay)
        val manager = PreferenceManager(themed).apply { sharedPreferencesName = source.preferenceKey() }
        return manager.createPreferenceScreen(themed).also(source::setupPreferenceScreen)
    }

    private fun describe(screen: PreferenceScreen?): JsonArray =
        JsonArray(screen?.flatten().orEmpty().mapNotNull(::describe))

    private fun PreferenceGroup.flatten(): List<Preference> = (0 until preferenceCount).flatMap { index ->
        val preference = getPreference(index)
        when {
            !preference.isVisible -> emptyList()
            preference is PreferenceGroup -> preference.flatten()
            else -> listOf(preference)
        }
    }

    private fun describe(preference: Preference): JsonObject? {
        val key = preference.key ?: return null
        return when (preference) {
            is CheckBoxPreference -> entry(key, CHECK_BOX, preference) { put("value", preference.isChecked) }
            is SwitchPreferenceCompat -> entry(key, SWITCH, preference) { put("value", preference.isChecked) }
            is EditTextPreference -> entry(key, TEXT, preference) {
                put("value", preference.text.orEmpty())
                put("text", preference.text.orEmpty())
                put("dialogTitle", preference.dialogTitle?.toString())
                put("dialogMessage", preference.dialogMessage?.toString())
            }
            is ListPreference -> entry(key, LIST, preference) {
                put("valueIndex", preference.findIndexOfValue(preference.value))
                put("entries", preference.entries.toJson())
                put("entryValues", preference.entryValues.toJson())
            }
            is MultiSelectListPreference -> entry(key, MULTI_SELECT, preference) {
                put("values", JsonArray(preference.values.map(::JsonPrimitive)))
                put("entries", preference.entries.toJson())
                put("entryValues", preference.entryValues.toJson())
            }
            else -> null
        }
    }

    private inline fun entry(
        key: String,
        kind: String,
        preference: Preference,
        crossinline value: JsonObjectBuilder.() -> Unit,
    ) = buildJsonObject {
        put("key", key)
        putJsonObject(kind) {
            put("title", preference.title?.toString())
            put("summary", preference.summary?.toString().orEmpty())
            value()
        }
    }

    private fun Array<CharSequence>?.toJson() = JsonArray(orEmpty().map { JsonPrimitive(it.toString()) })

    private fun JsonObject.value(): Any? {
        (this[CHECK_BOX] as? JsonObject ?: this[SWITCH] as? JsonObject)?.let { return it.boolean("value") }
        (this[TEXT] as? JsonObject)?.let { return it.text("value") }
        (this[LIST] as? JsonObject)?.let { return it["entryValues"].strings().getOrNull(it.int("valueIndex") ?: -1) }
        (this[MULTI_SELECT] as? JsonObject)?.let { return it["values"].strings().toSet() }
        return null
    }

    private companion object {
        const val CHECK_BOX = "checkBoxPreference"
        const val SWITCH = "switchPreferenceCompat"
        const val TEXT = "editTextPreference"
        const val LIST = "listPreference"
        const val MULTI_SELECT = "multiSelectListPreference"
    }
}
