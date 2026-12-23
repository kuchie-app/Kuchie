package app.kuchie.reader

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapRegionDecoder
import android.graphics.Rect
import android.icu.text.Transliterator
import android.os.Build
import androidx.core.graphics.scale
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.common.MlKit
import com.google.mlkit.common.MlKitException
import com.google.mlkit.common.model.DownloadConditions
import com.google.mlkit.common.model.RemoteModelManager
import com.google.mlkit.nl.languageid.LanguageIdentification
import com.google.mlkit.nl.translate.TranslateLanguage
import com.google.mlkit.nl.translate.TranslateRemoteModel
import com.google.mlkit.nl.translate.Translation
import com.google.mlkit.nl.translate.Translator
import com.google.mlkit.nl.translate.TranslatorOptions
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.Text
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.TextRecognizer
import com.google.mlkit.vision.text.chinese.ChineseTextRecognizerOptions
import com.google.mlkit.vision.text.japanese.JapaneseTextRecognizerOptions
import com.google.mlkit.vision.text.korean.KoreanTextRecognizerOptions
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.Closeable
import java.io.IOException
import java.nio.Buffer
import java.nio.ByteBuffer
import java.util.concurrent.ExecutionException
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException
import kotlin.math.max
import kotlin.math.min

/**
 * Page translation on the device: ML Kit reads the text of a page and translates it. The Dart
 * side is lib/src/features/manga_book/presentation/reader/translation/page_translation_service.dart.
 */
object PageTranslationBridge {

    // Reading and translating apart: a language downloading must not hold up the page on screen.
    private val reading = Executors.newSingleThreadExecutor { background(it, "kuchie-read") }
    private val translating = Executors.newSingleThreadExecutor { background(it, "kuchie-translate") }

    private fun background(task: Runnable, name: String) =
        Thread(task, name).apply { priority = Thread.NORM_PRIORITY - 1 }

    fun register(context: Context, messenger: BinaryMessenger) {
        MethodChannel(messenger, "kuchie/page_translation").setMethodCallHandler { call, result ->
            when (call.method) {
                "capabilities" -> result.success(mapOf("ocr" to "text", "translate" to true))
                "recognize" -> result.answer("ocr_failed", reading) {
                    start(context)
                    PixelPage(call.argument("rgba")!!, call.argument("width")!!, call.argument("height")!!)
                        .use { read(it, call.argument("language")) }
                }
                "recognizeFile" -> result.answer("ocr_failed", reading) {
                    start(context)
                    openFile(call.argument("path")!!).use { read(it, call.argument("language")) }
                }
                "identifyLanguage" -> result.answer("language_failed", translating) {
                    start(context)
                    languageOf(call.arguments as String)
                }
                "languageStatus" -> result.answer("language_failed", translating) {
                    start(context)
                    status(call.argument("source"), call.argument<String>("target")!!)
                }
                "translate" -> translating.execute { answerTranslation(context, call, result) }
                else -> result.notImplemented()
            }
        }
    }

    private var started = false

    /** On first use, not with the app: most sessions never translate. */
    @Synchronized
    private fun start(context: Context) {
        if (started) return
        MlKit.initialize(context.applicationContext)
        started = true
    }

    /** Gives the models back while Kuchie is out of sight; they load again when needed. */
    fun release() {
        reading.execute(Script::closeAll)
        translating.execute {
            translators.values.forEach(Translator::close)
            translators.clear()
        }
    }

    // Reading

    /** A page's pixels, a part at a time: a webtoon strip is too tall to hold whole. */
    private interface Page : Closeable {
        val width: Int
        val height: Int
        fun part(top: Int, bottom: Int): Bitmap
        override fun close() {}
    }

    private class PixelPage(rgba: ByteArray, override val width: Int, override val height: Int) : Page {
        // As a Buffer for moving about: Android 7 to 8 lack ByteBuffer's own limit() and position().
        private val bytes = ByteBuffer.wrap(rgba)
        private val pixels: Buffer = bytes

        override fun part(top: Int, bottom: Int): Bitmap {
            val part = Bitmap.createBitmap(width, bottom - top, Bitmap.Config.ARGB_8888)
            pixels.clear()
            pixels.limit(bottom * width * 4).position(top * width * 4)
            part.copyPixelsFromBuffer(bytes)
            return part
        }
    }

    private class FilePage(private val decoder: BitmapRegionDecoder) : Page {
        override val width = decoder.width
        override val height = decoder.height
        override fun part(top: Int, bottom: Int): Bitmap =
            decoder.decodeRegion(Rect(0, top, width, bottom), null) ?: throw IOException("Cannot read the page")
        override fun close() = decoder.recycle()
    }

    private class WholePage(private val image: Bitmap) : Page {
        override val width = image.width
        override val height = image.height
        override fun part(top: Int, bottom: Int): Bitmap = Bitmap.createBitmap(image, 0, top, width, bottom - top)
    }

    private fun openFile(path: String): Page = try {
        @Suppress("DEPRECATION")
        FilePage(BitmapRegionDecoder.newInstance(path, false) ?: throw IOException("No decoder"))
    } catch (_: IOException) {
        // Formats Android reads only whole, such as GIF.
        WholePage(BitmapFactory.decodeFile(path) ?: throw IOException("Cannot read the page"))
    }

    /** ML Kit reads one script at a time, each with Latin letters beside it. */
    private enum class Script(
        val languages: Set<String>,
        private val own: Set<Character.UnicodeScript>,
        private val open: () -> TextRecognizer,
    ) {
        LATIN(
            emptySet(),
            setOf(Character.UnicodeScript.LATIN),
            { TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS) },
        ),
        JAPANESE(
            setOf("ja"),
            setOf(Character.UnicodeScript.HIRAGANA, Character.UnicodeScript.KATAKANA, Character.UnicodeScript.HAN),
            { TextRecognition.getClient(JapaneseTextRecognizerOptions.Builder().build()) },
        ),
        KOREAN(
            setOf("ko"),
            setOf(Character.UnicodeScript.HANGUL),
            { TextRecognition.getClient(KoreanTextRecognizerOptions.Builder().build()) },
        ),
        CHINESE(
            setOf("zh"),
            setOf(Character.UnicodeScript.HAN),
            { TextRecognition.getClient(ChineseTextRecognizerOptions.Builder().build()) },
        );

        fun read(image: Bitmap): Text {
            val recognizer = opened.getOrPut(this) {
                // A recognizer holds some 20 MB: only the one in use stays.
                closeAll()
                open()
            }
            return Tasks.await(recognizer.process(InputImage.fromBitmap(image, 0)), 60, TimeUnit.SECONDS)
        }

        /** What this script makes of [text]. */
        fun judge(text: Text): Verdict {
            var score = 0f
            var kana = 0
            for (line in text.textBlocks.flatMap { it.lines }) {
                if (line.confidence < SURE) continue
                val scripts = line.text.codePoints().toArray().map(Character.UnicodeScript::of)
                kana += scripts.count { it in KANA }
                // Japanese, Chinese and Korean say with one letter what takes Latin about three.
                val weight = if (this == LATIN) 1 else 3
                // Squared: Chinese read as Japanese comes out as similar letters, less surely.
                score += scripts.count { it in own } * weight * line.confidence * line.confidence
            }
            // Han letters alone are Chinese, and with kana between them Japanese.
            val fits = when (this) {
                JAPANESE -> kana > 0
                CHINESE -> kana == 0
                else -> true
            }
            return Verdict(if (fits) score else score / 2, sure = fits && score >= ENOUGH)
        }

        companion object {
            private const val SURE = .5f
            private val KANA = setOf(Character.UnicodeScript.HIRAGANA, Character.UnicodeScript.KATAKANA)
            private val opened = HashMap<Script, TextRecognizer>()

            fun closeAll() {
                opened.values.forEach(TextRecognizer::close)
                opened.clear()
            }

            fun of(language: String?): Script? = language?.let { code ->
                val base = code.substringBefore('-').lowercase()
                entries.firstOrNull { base in it.languages } ?: LATIN
            }
        }
    }

    private class Verdict(val score: Float, val sure: Boolean)

    /** The script of the last page read: the next page is most likely in it too. */
    private var lastScript = Script.LATIN

    private class Block(val text: String, val bounds: Rect, val words: List<Rect>, val slice: Int?, val vertical: Boolean)

    /** Set from top to bottom, as Japanese often is. */
    private val Text.Line.isColumn
        get() = boundingBox?.let { text.length > 1 && it.height() > it.width() * 3 / 2 } == true

    private fun read(page: Page, language: String?): Map<String, Any?> {
        var script = Script.of(language) ?: lastScript
        var sure = false
        val blocks = ArrayList<Block>()
        val parts = parts(page.width, page.height)
        for ((slice, part) in parts.withIndex()) {
            val image = page.part(part.first, part.second)
            val factor = min(1f, MAX_READ_WIDTH / image.width)
            val shown = if (factor < 1) {
                image.scale((image.width * factor).toInt(), max(1, (image.height * factor).toInt()))
            } else {
                image
            }
            var text = script.read(shown)
            // A page with nothing on it in the language of its series has no text. While the
            // language is not known it may be in a script this one does not see.
            if (!sure && (text.textBlocks.isNotEmpty() || language == null)) {
                var best = script.judge(text)
                if (!best.sure) {
                    // Not this script, by the look of it: the one that makes the most of it.
                    for (other in Script.entries - script) {
                        val otherText = other.read(shown)
                        val verdict = other.judge(otherText)
                        if (verdict.score > best.score) {
                            best = verdict
                            text = otherText
                            script = other
                        }
                    }
                }
                sure = best.sure
            }
            if (shown !== image) shown.recycle()
            image.recycle()

            val overlap = page.width / 2
            val top = if (part.first == 0) 0 else part.first + overlap / 2
            val bottom = if (part.second == page.height) page.height else part.second - overlap / 2
            for (block in text.textBlocks) {
                val bounds = block.boundingBox?.onPage(factor, part.first) ?: continue
                // Text in both of two overlapping parts belongs to the one it is nearer the middle of.
                if (parts.size > 1 && bounds.centerY() !in top until bottom) continue
                val vertical = block.lines.sumOf { line -> (if (line.isColumn) 1 else -1).toInt() } > 0
                // Art read as letters is all unsure. Beside a line that is not, an unsure one is
                // still text: a column of Japanese often stays just under.
                if (block.lines.none { it.confidence >= UNREADABLE }) continue
                val lines = block.lines.filter { it.confidence >= UNREADABLE / 2 }
                    .let { if (vertical) it.sortedByDescending { line -> line.boundingBox?.centerX() ?: 0 } else it }
                blocks += Block(
                    text = lines.joinToString("\n") { it.text },
                    bounds = bounds,
                    words = lines.flatMap { it.elements }.mapNotNull { it.boundingBox?.onPage(factor, part.first) },
                    slice = slice.takeIf { parts.size > 1 },
                    vertical = vertical,
                )
            }
        }
        if (sure) lastScript = script
        val width = page.width.toDouble()
        val height = page.height.toDouble()
        fun Rect.shares() = listOf(left / width, top / height, width() / width, height() / height)
        return mapOf(
            "language" to blocks.joinToString("\n") { it.text }.takeIf(String::isNotBlank)?.let(::languageOf),
            "blocks" to blocks.map { block ->
                val (x, y, w, h) = block.bounds.shares()
                buildMap<String, Any> {
                    put("text", block.text)
                    put("x", x)
                    put("y", y)
                    put("w", w)
                    put("h", h)
                    block.slice?.let { put("slice", it) }
                    if (block.vertical) put("v", true)
                    if (block.words.isNotEmpty()) put("g", block.words.map { it.shares() })
                }
            },
            "paragraphs" to true,
            "width" to page.width,
            "height" to page.height,
        )
    }

    /** A tall page in parts one and a half times as tall as wide, overlapping by half its width. */
    private fun parts(width: Int, height: Int): List<Pair<Int, Int>> {
        val tall = max(width * 3 / 2, 1)
        if (height <= tall * 4 / 3) return listOf(0 to height)
        return buildList {
            var top = 0
            while (true) {
                val bottom = min(top + tall, height)
                add(top to bottom)
                if (bottom == height) break
                top = bottom - width / 2
            }
        }
    }

    private fun Rect.onPage(factor: Float, top: Int) = Rect(
        (left / factor).toInt(),
        (this.top / factor).toInt() + top,
        (right / factor).toInt(),
        (bottom / factor).toInt() + top,
    )

    /** Wider pages are read at this width: letters are large enough, and it is much faster. */
    private const val MAX_READ_WIDTH = 1600f

    /** A score a page in the script reaches with a bubble or two of text. */
    private const val ENOUGH = 12f

    /** Lines read with less confidence than this are drawings, not text. */
    private const val UNREADABLE = .3f

    // Languages

    private fun languageOf(text: String): String? = LanguageIdentification.getClient().use { client ->
        Tasks.await(client.identifyLanguage(text), 20, TimeUnit.SECONDS)
            // "ja-Latn" is Japanese in Latin letters, which a page never is.
            .takeUnless { it == "und" || it.endsWith("-Latn") }
    }

    private fun model(language: String): String? = TranslateLanguage.fromLanguageTag(language)
        ?: TranslateLanguage.fromLanguageTag(language.substringBefore('-'))

    private fun status(source: String?, target: String): String {
        val languages = listOfNotNull(source, target).map { model(it) ?: return "unsupported" }
        val manager = RemoteModelManager.getInstance()
        val here = languages.all { language ->
            Tasks.await(manager.isModelDownloaded(TranslateRemoteModel.Builder(language).build()))
        }
        return if (here) "installed" else "supported"
    }

    // Translating

    /** The languages last used, oldest first; each keeps some 30 MB in memory. */
    private val translators = LinkedHashMap<Pair<String, String>, Translator>()

    private class Unsupported(language: String) : Exception("ML Kit has no $language")

    private fun answerTranslation(context: Context, call: MethodCall, result: MethodChannel.Result) {
        val outcome = runCatching {
            start(context)
            translate(call.argument("texts")!!, call.argument("source"), call.argument("target")!!)
        }
        onMain {
            outcome.fold(result::success) { error ->
                val cause = (error as? ExecutionException)?.cause ?: error
                val passing = cause is TimeoutException || cause is IOException ||
                    cause is MlKitException && cause.errorCode in PASSING
                result.error(if (passing) "translate_retry" else "translate_failed", cause.message, null)
            }
        }
    }

    private fun translate(texts: List<String>, source: String?, target: String): List<String> {
        val from = (source ?: languageOf(texts.joinToString("\n")) ?: "en").let { model(it) ?: throw Unsupported(it) }
        val to = model(target) ?: throw Unsupported(target)
        val translated = if (from == to) {
            texts
        } else {
            val translator = translators.remove(from to to) ?: Translation.getClient(
                TranslatorOptions.Builder().setSourceLanguage(from).setTargetLanguage(to).build(),
            )
            translators[from to to] = translator
            if (translators.size > 1) translators.remove(translators.keys.first())?.close()
            Tasks.await(translator.downloadModelIfNeeded(DownloadConditions.Builder().build()), 3, TimeUnit.MINUTES)
            texts.map { if (it.isBlank()) it else Tasks.await(translator.translate(it), 60, TimeUnit.SECONDS) }
        }
        return if (to == TranslateLanguage.CHINESE && target.contains("Hant", ignoreCase = true)) {
            translated.map(::traditional)
        } else {
            translated
        }
    }

    /** ML Kit writes Simplified Chinese only. */
    private fun traditional(text: String): String =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) toTraditional.transliterate(text) else text

    private val toTraditional by lazy { Transliterator.getInstance("Simplified-Traditional") }

    /** Failures that say nothing about the languages: no network, or a service still starting. */
    private val PASSING = setOf(
        MlKitException.UNAVAILABLE,
        MlKitException.ABORTED,
        MlKitException.CANCELLED,
        MlKitException.DEADLINE_EXCEEDED,
        MlKitException.INTERNAL,
    )
}
