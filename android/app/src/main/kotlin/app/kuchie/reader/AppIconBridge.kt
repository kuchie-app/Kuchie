package app.kuchie.reader

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.BitmapFactory
import android.media.ThumbnailUtils
import androidx.core.content.pm.ShortcutInfoCompat
import androidx.core.content.pm.ShortcutManagerCompat
import androidx.core.graphics.drawable.IconCompat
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
                "pictureShortcut" -> {
                    val path = call.arguments as String
                    result.answer("shortcut_failed") { addPictureShortcut(context, path) }
                }
                else -> result.notImplemented()
            }
        }
    }

    /** A shortcut to Kuchie with the picture at [path]; the launcher asks where it goes. */
    private fun addPictureShortcut(context: Context, path: String): Boolean {
        if (!ShortcutManagerCompat.isRequestPinShortcutSupported(context)) return false
        val launch = context.packageManager.getLaunchIntentForPackage(context.packageName) ?: return false
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        // The size launchers draw an adaptive icon at, at the highest density.
        val size = 432
        val options = BitmapFactory.Options().apply {
            inSampleSize = (minOf(bounds.outWidth, bounds.outHeight) / size).coerceAtLeast(1)
        }
        val picture = BitmapFactory.decodeFile(path, options) ?: return false
        val square = ThumbnailUtils.extractThumbnail(picture, size, size)
        val shortcut = ShortcutInfoCompat.Builder(context, "picture-${System.currentTimeMillis()}")
            .setShortLabel(context.getString(R.string.app_name))
            .setIcon(IconCompat.createWithAdaptiveBitmap(square))
            .setIntent(launch.setAction(Intent.ACTION_MAIN))
            .build()
        return ShortcutManagerCompat.requestPinShortcut(context, shortcut, null)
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
