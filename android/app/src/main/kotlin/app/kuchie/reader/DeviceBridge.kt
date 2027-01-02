package app.kuchie.reader

import android.app.Activity
import android.app.ActivityManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import android.os.PowerManager
import android.os.StatFs
import android.view.Display
import android.view.WindowManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** What the device is and does: memory, battery saver, storage, and its screen cutout. */
class DeviceBridge(private val activity: Activity) {

    private var saver: BroadcastReceiver? = null
    private var topRate = false
    private val powerManager get() = activity.getSystemService(Context.POWER_SERVICE) as PowerManager

    fun register(messenger: BinaryMessenger) {
        val power = MethodChannel(messenger, "kuchie/power")
        power.setMethodCallHandler { call, result ->
            when (call.method) {
                "isLowPowerModeEnabled" -> result.success(powerManager.isPowerSaveMode)
                else -> result.notImplemented()
            }
        }
        saver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                power.invokeMethod("lowPowerModeChanged", powerManager.isPowerSaveMode)
            }
        }.also {
            activity.registerReceiver(it, IntentFilter(PowerManager.ACTION_POWER_SAVE_MODE_CHANGED))
        }

        MethodChannel(messenger, "kuchie/device").setMethodCallHandler { call, result ->
            when (call.method) {
                "physicalMemory" -> result.success(physicalMemory(activity))
                "lowPowerMode" -> result.success(powerManager.isPowerSaveMode)
                "apiLevel" -> result.success(Build.VERSION.SDK_INT)
                "topRefreshRate" -> result.success(rates().maxOfOrNull { it.refreshRate }?.toDouble())
                "useTopRefreshRate" -> {
                    topRate = call.arguments == true
                    applyRefreshRate()
                    result.success(null)
                }
                "wallpaperPalettes" -> result.success(wallpaperPalettes())
                "hideInRecents" -> {
                    hideInRecents(call.arguments == true)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(messenger, "kuchie/storage").setMethodCallHandler { call, result ->
            when (call.method) {
                "capacity" -> result.answer("storage_failed") {
                    val disk = StatFs(activity.filesDir.path)
                    mapOf("total" to disk.totalBytes, "free" to disk.availableBytes)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(messenger, "kuchie/display_cutout").setMethodCallHandler { call, result ->
            when (call.method) {
                "setDrawUnderCutout" -> {
                    drawUnderCutout(call.argument<Boolean>("enable") == true)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    fun dispose() {
        saver?.let(activity::unregisterReceiver)
        saver = null
    }

    /** What the screen in use can do at the resolution it is set to. */
    @Suppress("DEPRECATION")
    private fun rates(): List<Display.Mode> {
        val screen: Display? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            activity.display
        } else {
            activity.windowManager.defaultDisplay
        }
        if (screen == null) return emptyList()
        val now = screen.mode
        return screen.supportedModes.filter {
            it.physicalWidth == now.physicalWidth && it.physicalHeight == now.physicalHeight
        }
    }

    /**
     * Android picks an app's refresh rate, and some makers keep it at 60 Hz until the app asks. Called
     * again when the screen changes: a folding phone's screens have modes of their own.
     */
    fun applyRefreshRate() {
        // 0 leaves the choice to Android.
        val mode = if (topRate) rates().maxByOrNull { it.refreshRate }?.modeId ?: 0 else 0
        val window = activity.window
        if (window.attributes.preferredDisplayModeId == mode) return
        window.attributes = window.attributes.apply { preferredDisplayModeId = mode }
    }

    /** Material You: five palettes of thirteen shades, for lib/.../material_you.dart. */
    private fun wallpaperPalettes(): Map<String, List<Int>>? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return null
        val palettes = listOf(
            "accent1" to android.R.color.system_accent1_0,
            "accent2" to android.R.color.system_accent2_0,
            "accent3" to android.R.color.system_accent3_0,
            "neutral1" to android.R.color.system_neutral1_0,
            "neutral2" to android.R.color.system_neutral2_0,
        )
        // Each palette's shades have consecutive ids, light to dark.
        return palettes.associate { (name, first) -> name to List(13) { activity.getColor(first + it) } }
    }

    /**
     * Android may picture the app for its switcher before Flutter has drawn its cover. Before
     * Android 13 only a secure window prevents that, which also blocks screenshots.
     */
    private fun hideInRecents(hide: Boolean) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            activity.setRecentsScreenshotEnabled(!hide)
        } else if (hide) {
            activity.window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        } else {
            activity.window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
    }

    private fun drawUnderCutout(enable: Boolean) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return
        activity.window.attributes = activity.window.attributes.apply {
            layoutInDisplayCutoutMode = if (enable) {
                WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
            } else {
                WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_DEFAULT
            }
        }
    }
}

internal fun physicalMemory(context: Context): Long {
    val manager = context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
    return ActivityManager.MemoryInfo().also(manager::getMemoryInfo).totalMem
}
