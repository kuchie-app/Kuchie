package app.kuchie.reader

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Shader
import android.net.Uri
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.File
import kotlin.math.max
import kotlin.math.roundToInt

/** Takes the widget's rows and covers from lib/.../reading_widget_host.dart. */
object ReadingWidgetBridge {
    fun register(context: Context, messenger: BinaryMessenger) {
        MethodChannel(messenger, "kuchie/reading_widget").setMethodCallHandler { call, result ->
            when (call.method) {
                "placedFamilies" -> result.success(ReadingWidget.families(context))
                "update" -> result.answer("reading_widget_failed") {
                    ReadingWidgetStore.save(
                        context,
                        requireNotNull(call.argument<String>("json")),
                        call.argument<Map<String, ByteArray>>("covers").orEmpty(),
                    )
                    ReadingWidget.refresh(context)
                    true
                }
                // iPhone keeps the app awake between the calls; Android needs no such hold.
                "done" -> result.success(null)
                else -> result.notImplemented()
            }
        }
    }
}

/** What the widget shows while Kuchie is not running. */
private object ReadingWidgetStore {

    private fun folder(context: Context) = File(context.filesDir, "reading_widget")

    @Synchronized
    fun save(context: Context, json: String, covers: Map<String, ByteArray>) {
        val folder = folder(context).apply { mkdirs() }
        folder.listFiles { file -> file.extension == "png" && file.nameWithoutExtension !in covers }
            ?.forEach { it.delete() }
        for ((id, bytes) in covers) cover(folder, id).writeBytes(bytes)
        File(folder, "rows.json").writeText(json)
    }

    @Synchronized
    fun rows(context: Context): JSONObject? = runCatching {
        JSONObject(File(folder(context), "rows.json").readText())
    }.getOrNull()

    private fun cover(folder: File, id: String) = File(folder, "${id.toLongOrNull() ?: 0}.png")

    fun cover(context: Context, id: String): Bitmap? =
        BitmapFactory.decodeFile(cover(folder(context), id).path)
}

/** Home screen widget: the series read last, one tap from their next page. */
class ReadingWidget : AppWidgetProvider() {

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) manager.updateAppWidget(id, Drawing(context, manager.getAppWidgetOptions(id)).views())
    }

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) {
        manager.updateAppWidget(id, Drawing(context, options).views())
    }

    companion object {
        private fun ids(context: Context) = AppWidgetManager.getInstance(context)
            .getAppWidgetIds(ComponentName(context, ReadingWidget::class.java))

        fun families(context: Context): List<String> {
            val manager = AppWidgetManager.getInstance(context)
            return ids(context).map { WidgetSize.of(manager.getAppWidgetOptions(it)).family }.distinct()
        }

        fun refresh(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            for (id in ids(context)) {
                manager.updateAppWidget(id, Drawing(context, manager.getAppWidgetOptions(id)).views())
            }
        }
    }
}

/** The sizes by the names the iPhone widget has, which the app plans its covers by. */
private enum class WidgetSize(val family: String) {
    Small("systemSmall"),
    Medium("systemMedium"),
    Large("systemLarge"),
    ;

    companion object {
        fun of(options: Bundle): WidgetSize {
            val width = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 250)
            val height = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 110)
            return when {
                width < 200 -> Small
                height < 260 -> Medium
                else -> Large
            }
        }
    }
}

private class Drawing(private val context: Context, private val options: Bundle) {

    private class Item(json: JSONObject) {
        val id: String = json.optString("id")
        val title: String = json.optString("title")
        val chapter: String = json.optString("chapter")
        val progress = (json.optDouble("progress", 0.0) * 100).roundToInt().coerceIn(0, 100)
        val badge = json.textOrNull("newChapters")
        val link: String = json.optString("link")
        val next = json.optBoolean("next")
    }

    private val size = WidgetSize.of(options)
    private val rows = ReadingWidgetStore.rows(context)
    private val nextLabel = rows?.optJSONObject("labels")?.textOrNull("next").orEmpty()

    fun views(): RemoteViews {
        val labels = rows?.optJSONObject("labels")
        if (rows?.optBoolean("locked") == true) {
            return notice(labels?.textOrNull("locked").orEmpty(), R.drawable.ic_widget_lock)
        }
        val list = rows?.optJSONArray("items")
        val items = (0 until (list?.length() ?: 0)).mapNotNull { list?.optJSONObject(it)?.let(::Item) }
        val first = items.firstOrNull()
            ?: return notice(labels?.textOrNull("empty") ?: context.getString(R.string.reading_widget_empty), null)
        return when {
            size == WidgetSize.Small -> small(first)
            rows?.optString("style") == "list" -> list(first, items.drop(1))
            else -> shelf(items)
        }
    }

    private fun notice(text: String, icon: Int?) = RemoteViews(context.packageName, R.layout.widget_notice).apply {
        setTextViewText(R.id.text, text)
        icon?.let { setImageViewResource(R.id.icon, it) }
        setOnClickPendingIntent(R.id.root, open("kuchie://"))
    }

    private fun small(item: Item) = RemoteViews(context.packageName, R.layout.widget_small).apply {
        val width = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 110)
        val height = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 110)
        fill(this, item)
        setImageViewBitmap(R.id.cover, cover(item, dp(width), dp(height), 24))
        setOnClickPendingIntent(R.id.root, open(item.link))
    }

    private fun list(first: Item, others: List<Item>) =
        RemoteViews(context.packageName, R.layout.widget_list).apply {
            fill(this, first)
            setImageViewBitmap(R.id.cover, cover(first, dp(96), dp(144), 12))
            setOnClickPendingIntent(R.id.first, open(first.link))
            removeAllViews(R.id.rest)
            val height = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 110)
            val room = ((height - 28 - 110) / 52).coerceIn(0, 4)
            for (item in others.take(room)) {
                val row = RemoteViews(context.packageName, R.layout.widget_row)
                fill(row, item)
                row.setImageViewBitmap(R.id.cover, cover(item, dp(28), dp(42), 6))
                row.setOnClickPendingIntent(R.id.root, open(item.link))
                addView(R.id.rest, row)
            }
        }

    private fun shelf(items: List<Item>) = RemoteViews(context.packageName, R.layout.widget_shelf).apply {
        val lines = listOf(R.id.row_one, R.id.row_two)
        val used = if (size == WidgetSize.Large && items.size > COLUMNS) 2 else 1
        for ((line, id) in lines.withIndex()) {
            removeAllViews(id)
            setViewVisibility(id, if (line < used) View.VISIBLE else View.GONE)
            if (line >= used) continue
            for (item in items.drop(line * COLUMNS).take(COLUMNS)) {
                val view = RemoteViews(context.packageName, R.layout.widget_shelf_item)
                fill(view, item)
                view.setImageViewBitmap(R.id.cover, cover(item, dp(100), dp(150), 12))
                view.setOnClickPendingIntent(R.id.root, open(item.link))
                addView(id, view)
            }
        }
    }

    private fun fill(view: RemoteViews, item: Item) {
        view.setTextViewText(R.id.title, item.title)
        view.setTextViewText(R.id.chapter, item.chapter)
        view.setViewVisibility(R.id.chapter, if (item.chapter.isEmpty()) View.GONE else View.VISIBLE)
        view.setTextViewText(R.id.badge, item.badge)
        view.setViewVisibility(R.id.badge, if (item.badge == null) View.GONE else View.VISIBLE)
        // Rows without a bar or a pill of their own ignore these.
        if (view.layoutId == R.layout.widget_row) return
        view.setProgressBar(R.id.progress, 100, item.progress, false)
        if (view.layoutId == R.layout.widget_shelf_item) return
        val showsNext = item.next && nextLabel.isNotEmpty()
        view.setTextViewText(R.id.next, nextLabel)
        view.setViewVisibility(R.id.next, if (showsNext) View.VISIBLE else View.GONE)
        view.setViewVisibility(R.id.progress, if (showsNext) View.GONE else View.VISIBLE)
    }

    private fun open(link: String): PendingIntent = PendingIntent.getActivity(
        context,
        0,
        Intent(Intent.ACTION_VIEW, Uri.parse(link), context, MainActivity::class.java),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )

    private fun dp(value: Int) = (value * context.resources.displayMetrics.density).roundToInt()

    /** The cover cropped to this shape with round corners, which a widget cannot do itself. */
    private fun cover(item: Item, width: Int, height: Int, radius: Int): Bitmap {
        val source = ReadingWidgetStore.cover(context, item.id)
        // A launcher takes only so much picture per widget, and covers arrive 240 pixels wide.
        val shrink = (MAX_COVER_WIDTH.toFloat() / width).coerceAtMost(1f)
        val w = (width * shrink).roundToInt().coerceAtLeast(1)
        val h = (height * shrink).roundToInt().coerceAtLeast(1)
        val out = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
        if (source == null) {
            paint.color = context.getColor(R.color.widget_empty_cover)
        } else {
            val scale = max(w.toFloat() / source.width, h.toFloat() / source.height)
            paint.shader = BitmapShader(source, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP).apply {
                setLocalMatrix(
                    Matrix().apply {
                        setScale(scale, scale)
                        postTranslate((w - source.width * scale) / 2, 0f)
                    },
                )
            }
        }
        val corner = dp(radius) * shrink
        Canvas(out).drawRoundRect(RectF(0f, 0f, w.toFloat(), h.toFloat()), corner, corner, paint)
        source?.recycle()
        return out
    }

    private companion object {
        const val COLUMNS = 3
        const val MAX_COVER_WIDTH = 360
    }
}

private fun JSONObject.textOrNull(key: String): String? =
    if (isNull(key)) null else optString(key).takeIf(String::isNotEmpty)
