package app.kuchie.extensions

import android.content.Context
import eu.kanade.tachiyomi.network.NetworkHelper
import eu.kanade.tachiyomi.source.Source
import eu.kanade.tachiyomi.source.model.MangasPage
import eu.kanade.tachiyomi.source.model.Page
import eu.kanade.tachiyomi.source.model.SChapter
import eu.kanade.tachiyomi.source.model.SManga
import eu.kanade.tachiyomi.source.online.HttpSource
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonObject

/** Runs one request of the app on an extension and describes the answer as JSON. */
@Suppress("DEPRECATION")
internal class SourceCalls(
    private val network: NetworkHelper,
    private val images: ImageProxy,
    context: Context,
) {
    private val preferences = SourcePreferences(context)

    fun run(extension: LoadedExtension, body: JsonObject): JsonElement = runBlocking {
        val method = body.text("method")
        if (method == "extensionInfo") return@runBlocking describe(extension)

        val source = extension.source(body.text("sourceId"))
        val saved = body.objects("preferences")
        val changedKey = saved.firstNotNullOfOrNull { it.text("changedPreferenceKey") }
        preferences.restore(source, saved, except = changedKey)
        val page = body.int("page") ?: 1
        when (method) {
            "getPopularManga" -> mangas(source, source.getPopularManga(page))
            "getLatestManga" -> mangas(
                source,
                if (source.supportsLatest) source.getLatestUpdates(page) else source.getPopularManga(page),
            )
            "getSearchManga" -> {
                val filters = SourceFilters.apply(source.getFilterList(), body.objects("filterList"))
                mangas(source, source.getSearchManga(page, body.text("search").orEmpty(), filters))
            }
            "filtersManga" -> SourceFilters.toJson(source.getFilterList())
            "getDetailsManga" -> manga(
                source,
                source.getMangaUpdate(body.manga(source), emptyList(), fetchDetails = true, fetchChapters = false)
                    .manga(),
            )
            "getChapterList" -> JsonArray(
                source.getMangaUpdate(body.manga(source), emptyList(), fetchDetails = false, fetchChapters = true)
                    .chapters().map { chapter(source, it) },
            )
            "getPageList" -> JsonArray(
                source.getPageList(body.chapter(source)).mapIndexed { index, item -> page(source, index, item) },
            )
            "getMangaUrl" -> JsonPrimitive((source as? HttpSource)?.getMangaUrl(body.manga(source)).orEmpty())
            "getChapterUrl" -> JsonPrimitive((source as? HttpSource)?.getChapterUrl(body.chapter(source)).orEmpty())
            "preferencesManga" -> preferences.read(source)
            "setPreferenceManga" -> preferences.change(source, saved, changedKey)
            else -> throw IllegalArgumentException("Unknown method: $method")
        }
    }

    private fun describe(extension: LoadedExtension) = buildJsonObject {
        val sources = extension.refresh()
        require(sources.isNotEmpty()) { "No sources found in extension" }
        put("packageName", extension.packageName)
        put("itemType", "manga")
        put(
            "sources",
            JsonArray(
                sources.map { source ->
                    buildJsonObject {
                        put("id", source.id.toString())
                        put("name", source.name)
                        put("lang", source.lang.ifEmpty { source.language })
                        put("baseUrl", (source as? HttpSource)?.home().orEmpty())
                        put("supportsLatest", source.supportsLatest)
                    }
                },
            ),
        )
    }

    private fun HttpSource.home() = runCatching { getHomeUrl() }.getOrElse { baseUrl }

    private fun mangas(source: Source, page: MangasPage) = buildJsonObject {
        put("mangas", JsonArray(page.mangas.map { manga(source, it) }))
        put("hasNextPage", page.hasNextPage)
    }

    private fun manga(source: Source, manga: SManga) = buildJsonObject {
        val cover = manga.thumbnail_url?.takeIf(String::isNotBlank)
        put("url", manga.wireUrl(source.id))
        put("title", orNull(manga::title).orEmpty())
        put("artist", manga.artist)
        put("author", manga.author)
        put("description", manga.description)
        put("genre", manga.genre)
        put("status", manga.status)
        put("thumbnail_url", if (cover != null && source is HttpSource) images.cover(source, cover) else cover)
    }

    private fun chapter(source: Source, chapter: SChapter) = buildJsonObject {
        put("url", chapter.wireUrl(source.id))
        put("name", orNull(chapter::name).orEmpty())
        put("date_upload", chapter.date_upload)
        put("chapter_number", chapter.chapter_number)
        put("scanlator", chapter.scanlator)
    }

    private fun page(source: Source, index: Int, page: Page) = buildJsonObject {
        put("index", index)
        if (source !is HttpSource) {
            put("imageUrl", page.imageUrl ?: page.url)
            return@buildJsonObject
        }
        val request = if (images.isNeeded(source, page)) null else source.hostImageRequest(page)
        if (request == null || request.method != "GET") {
            put("imageUrl", images.page(source, index, page))
        } else {
            put("imageUrl", request.url.toString())
            putJsonObject("headers") {
                for ((name, value) in request.headers) put(name, value)
            }
        }
    }

    private fun JsonObject.manga(source: Source): SManga {
        val data = requireNotNull(this["mangaData"] as? JsonObject) { "mangaData is required" }
        val (url, memo) = SourceMemo.split(source.id, data.text("url").orEmpty())
        return SManga.create().also {
            it.url = url
            it.memo = memo
            it.title = data.text("title").orEmpty()
            it.description = data.text("description")
        }
    }

    private fun JsonObject.chapter(source: Source): SChapter {
        val data = requireNotNull(this["chapterData"] as? JsonObject) { "chapterData is required" }
        val (url, memo) = SourceMemo.split(source.id, data.text("url").orEmpty())
        return SChapter.create().also {
            it.url = url
            it.memo = memo
            it.name = data.text("name").orEmpty()
            it.scanlator = data.text("scanlator")
            it.chapter_number = (data["chapter_number"] as? JsonPrimitive)?.content?.toFloatOrNull() ?: 0f
            it.date_upload = (data["date_upload"] as? JsonPrimitive)?.content?.toLongOrNull() ?: 0L
        }
    }
}
