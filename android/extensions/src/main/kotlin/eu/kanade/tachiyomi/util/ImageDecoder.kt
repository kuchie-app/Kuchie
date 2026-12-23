package eu.kanade.tachiyomi.util

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import java.io.IOException
import java.io.InputStream

/**
 * Decodes images for extensions, with the formats this Android version reads.
 */
@Suppress("UNUSED")
object ImageDecoder {

    /**
     * Decode an image, or the first frame of an animated one. Blocking; safe to call from
     * several threads.
     *
     * @since tachiyomix 1.7
     * @param stream the encoded image, read to the end. The caller closes it.
     * @return a new [Bitmap.Config.ARGB_8888] bitmap, recycled by the caller.
     * @throws IOException if the image can't be decoded.
     */
    fun decode(stream: InputStream): Bitmap {
        val options = BitmapFactory.Options().apply { inPreferredConfig = Bitmap.Config.ARGB_8888 }
        return BitmapFactory.decodeStream(stream, null, options)
            ?: throw IOException("This image can't be decoded")
    }
}
