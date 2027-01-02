package eu.kanade.tachiyomi

import android.app.Application
import androidx.core.content.pm.PackageInfoCompat
import eu.kanade.tachiyomi.source.model.SManga
import uy.kohesive.injekt.Injekt
import uy.kohesive.injekt.api.get

/**
 * Used by extensions.
 */
@Suppress("UNUSED")
object AppInfo {
    private val packageInfo by lazy {
        val app = Injekt.get<Application>()
        app.packageManager.getPackageInfo(app.packageName, 0)
    }

    /** Version code of the host application, since extension-lib 1.3. */
    fun getVersionCode(): Int = PackageInfoCompat.getLongVersionCode(packageInfo).toInt()

    /** Version name of the host application, since extension-lib 1.3. */
    fun getVersionName(): String = packageInfo.versionName.orEmpty()

    /** Image MIME types the reader shows, since extension-lib 1.5. */
    fun getSupportedImageMimeTypes(): List<String> =
        listOf("image/jpeg", "image/png", "image/webp", "image/gif", "image/avif")

    /** Highest [SManga.ContentRating] the user allows in the app, since tachiyomix 1.7. */
    fun getMaxContentRating(): SManga.ContentRating = SManga.ContentRating.Adults
}
