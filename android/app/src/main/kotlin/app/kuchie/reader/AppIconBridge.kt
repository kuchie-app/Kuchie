package app.kuchie.reader

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** Settings › Appearance › App icon: each icon is a launcher entry, with one turned on. */
object AppIconBridge {

    /** The names lib/.../apple_app_icon.dart uses; null is the icon Kuchie comes with. */
    private val icons = linkedMapOf<String?, String>(
        null to "IconBookmarkScarf",
        "AppIcon-Kiri" to "IconKiri",
        "AppIcon-FramePeek" to "IconFramePeek",
        "AppIcon-PaperSeal" to "IconPaperSeal",
    )

    fun register(context: Context, messenger: BinaryMessenger) {
        MethodChannel(messenger, "kuchie/app_icon").setMethodCallHandler { call, result ->
            when (call.method) {
                "state" -> result.success(state(context))
                "setAlternateIcon" -> {
                    val name = call.arguments as String?
                    if (name !in icons) {
                        result.error("invalid_icon", "Unknown icon: $name", null)
                    } else {
                        apply(context, name)
                        result.success(state(context))
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun apply(context: Context, name: String?) {
        // The new entry first, so Kuchie never has none.
        for (icon in icons.keys.sortedBy { it != name }) {
            context.packageManager.setComponentEnabledSetting(
                component(context, icon),
                if (icon == name) {
                    PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                } else {
                    PackageManager.COMPONENT_ENABLED_STATE_DISABLED
                },
                PackageManager.DONT_KILL_APP,
            )
        }
    }

    private fun state(context: Context): Map<String, Any?> {
        val current = icons.keys.firstOrNull { name ->
            context.packageManager.getComponentEnabledSetting(component(context, name)) ==
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED
        }
        return mapOf("available" to hasEntry(context), "current" to current)
    }

    /** False in debug builds, whose launcher entry is the activity itself. */
    private fun hasEntry(context: Context) = try {
        context.packageManager.getActivityInfo(
            component(context, null),
            PackageManager.MATCH_DISABLED_COMPONENTS,
        )
        true
    } catch (_: PackageManager.NameNotFoundException) {
        false
    }

    private fun component(context: Context, name: String?) =
        ComponentName(context.packageName, "app.kuchie.reader.${icons[name]}")
}
