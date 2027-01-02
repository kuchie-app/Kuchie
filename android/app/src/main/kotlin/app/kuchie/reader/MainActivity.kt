package app.kuchie.reader

import android.content.ComponentCallbacks2
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.os.Bundle
import android.view.KeyEvent
import androidx.activity.OnBackPressedCallback
import dev.darttools.flutter_android_volume_keydown.FlutterAndroidVolumeKeydownPlugin
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine

// A FragmentActivity: the app lock's fingerprint prompt needs one, and the volume key plugin's
// own activity is not.
class MainActivity : FlutterFragmentActivity() {

    private val images = ImageBridge(this)
    private val device = DeviceBridge(this)
    private val downloads = DownloadsBridge(this)
    private val signIn = WebSignInBridge(this)
    private val files = FilesBridge()
    private val opened = OpenedFiles(this)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        images.register(messenger)
        device.register(messenger)
        downloads.register(messenger)
        signIn.register(messenger)
        files.register(messenger)
        opened.register(messenger)
        ExtensionBridge.register(applicationContext, messenger)
        AppIconBridge.register(applicationContext, messenger)
        ReadingWidgetBridge.register(applicationContext, messenger)
        PageTranslationBridge.register(applicationContext, messenger)
        PageCleanBridge.register(applicationContext, messenger)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        images.dispose()
        device.dispose()
        downloads.dispose()
        files.dispose()
        opened.dispose()
        super.cleanUpFlutterEngine(flutterEngine)
    }

    // The launcher opens an icon's alias, which has no settings of its own: without this Flutter misses
    // the ones in the manifest, among them the theme that keeps Android from tinting the whole app.
    override fun getMetaData(): Bundle? =
        packageManager.getActivityInfo(ComponentName(this, MainActivity::class.java), PackageManager.GET_META_DATA)
            .metaData

    override fun onCreate(savedInstanceState: Bundle?) {
        // Back on the first page leaves Kuchie as Home does. Android 11 and earlier would close it, and
        // the downloads with it. Added first, so Flutter's own pages come before it.
        onBackPressedDispatcher.addCallback(object : OnBackPressedCallback(true) {
            override fun handleOnBackPressed() {
                moveTaskToBack(true)
            }
        })
        super.onCreate(savedInstanceState)
        // Brought back after Android closed it, the files were imported before.
        if (savedInstanceState == null) opened.receive(intent)
    }

    override fun onNewIntent(intent: Intent) {
        // A sign-in's answer goes to the page that asked for it, not to the app's link handler.
        if (signIn.complete(intent.data) || opened.receive(intent)) return
        super.onNewIntent(intent)
    }

    override fun onTrimMemory(level: Int) {
        super.onTrimMemory(level)
        if (level >= ComponentCallbacks2.TRIM_MEMORY_UI_HIDDEN) PageTranslationBridge.release()
        // Hidden, or short of memory while in use, which only Android 13 and earlier say.
        if (level >= RUNNING_LOW) PageCleanBridge.release()
    }

    private companion object {
        // ComponentCallbacks2.TRIM_MEMORY_RUNNING_LOW, deprecated without a replacement.
        const val RUNNING_LOW = 10
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        device.applyRefreshRate()
    }

    override fun onResume() {
        super.onResume()
        signIn.onResume()
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean {
        val reader = FlutterAndroidVolumeKeydownPlugin.eventSink
        if (reader != null && (keyCode == KeyEvent.KEYCODE_VOLUME_DOWN || keyCode == KeyEvent.KEYCODE_VOLUME_UP)) {
            reader.success(keyCode == KeyEvent.KEYCODE_VOLUME_DOWN)
            return true
        }
        return super.onKeyDown(keyCode, event)
    }
}
