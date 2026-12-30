package app.kuchie.extensions

import android.content.ContextWrapper
import eu.kanade.tachiyomi.network.NetworkHelper
import eu.kanade.tachiyomi.source.Source
import eu.kanade.tachiyomi.source.model.FilterList
import eu.kanade.tachiyomi.source.model.MangasPage
import eu.kanade.tachiyomi.source.model.Page
import eu.kanade.tachiyomi.source.model.SChapter
import eu.kanade.tachiyomi.source.model.SChapter.ContentAccess
import eu.kanade.tachiyomi.source.model.SManga
import eu.kanade.tachiyomi.source.model.SMangaUpdate
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Before
import org.junit.Test
import java.util.Locale
import kotlin.time.Instant

/** What the app is told about a series and its chapters, from an extension built on tachiyomix 1.7. */
class SourceCallsTest {

    private val locale = Locale.getDefault()

    @Before
    fun useEnglishNumbers() = Locale.setDefault(Locale.ENGLISH)

    @After
    fun restoreLocale() = Locale.setDefault(locale)

    private fun details(edit: SManga.() -> Unit) = call("getDetailsManga", manga(edit)).jsonObject

    private fun description(edit: SManga.() -> Unit) =
        details(edit)["description"].takeUnless { it is JsonNull }?.jsonPrimitive?.content

    private fun chapterName(edit: SChapter.() -> Unit) =
        call("getChapterList", manga {}, SChapter.create().apply { url = "/1/1"; name = "Chapter 1"; edit() })
            .jsonArray.single().jsonObject["name"]!!.jsonPrimitive.content

    private fun manga(edit: SManga.() -> Unit) = SManga.create().apply { url = "/1"; title = "Lantern"; edit() }

    private fun call(method: String, manga: SManga, vararg chapters: SChapter) = network().let { network ->
        SourceCalls(network, ImageProxy(network), ContextWrapper(null)).run(
            LoadedExtension("test", listOf(FakeSource(manga, chapters.toList()))),
            buildJsonObject {
                put("method", method)
                putJsonObject("mangaData") { put("url", "/1") }
            },
        )
    }

    private fun network() = NetworkHelper(ContextWrapper(null))

    @Test
    fun `the description carries what the app has no place for`() {
        assertEquals(
            """
            ★★★★✬ 8.6 (1234)
            👁 1,200,000 · ♥ 34 · 🔖 7

            A story.

            **Publisher:** Kiri \[JP\] · **Year:** 2026

            **Alternative Names:**
            - Lentera
            - 1\. Laterne

            **Links:**
            - [Official site](https://kuchie.example/a%20%28b%29)
            """.trimIndent(),
            description {
                description = "A story.\n"
                rating = SManga.Rating(86, 1234)
                stats = SManga.Stats(views = 1_200_000, likes = 34, followers = 7)
                extraInfo = listOf(
                    SManga.ExtraInfo("Publisher", "Kiri [JP]"),
                    SManga.ExtraInfo("Year", "2026"),
                    SManga.ExtraInfo("Artist", " "),
                )
                altTitles = listOf("Lentera", "lantern", " ", "Lentera ", "1. Laterne")
                externalLinks = listOf(
                    SManga.ExternalLink("Official site", "https://kuchie.example/a (b)"),
                    SManga.ExternalLink("Store", ""),
                )
            },
        )
    }

    @Test
    fun `each fact stands on its own`() {
        assertEquals("★★★★★ 10", description { rating = SManga.Rating(100) })
        assertEquals("☆☆☆☆☆ 0", description { rating = SManga.Rating(0) })
        assertEquals("★★☆☆☆ 4.5", description { rating = SManga.Rating(45) })
        assertEquals("🔖 7\n\nA story.", description { description = "A story."; stats = SManga.Stats(followers = 7) })
        assertEquals("♥ 3 · **Year:** 2026", description {
            stats = SManga.Stats(likes = 3)
            extraInfo = listOf(SManga.ExtraInfo("Year", "2026"))
        })
        assertEquals("**Alternative Names:**\n- Lentera", description { altTitles = listOf("Lentera") })
    }

    @Test
    fun `a description with nothing to add stays as it is`() {
        assertEquals(" *A* story.\n", description { description = " *A* story.\n"; altTitles = listOf("LANTERN") })
        assertEquals(null, description {})
    }

    @Test
    fun `lists of series carry it too`() {
        val page = call("getPopularManga", manga { rating = SManga.Rating(80) }).jsonObject
        assertEquals("★★★★☆ 8", page["mangas"]!!.jsonArray.single().jsonObject["description"]!!.jsonPrimitive.content)
    }

    @Test
    fun `a chapter name shows a lock and music`() {
        assertEquals("Chapter 1", chapterName {})
        assertEquals("Chapter 1", chapterName { contentAccess = ContentAccess.Unlocked })
        assertEquals("🔒 Chapter 1", chapterName { contentAccess = ContentAccess.Locked })
        assertEquals("🔒 Chapter 1", chapterName { contentAccess = ContentAccess.Scheduled(Instant.DISTANT_FUTURE) })
        assertEquals("🔒 Chapter 1 ♫", chapterName { contentAccess = ContentAccess.Locked; hasMusic = true })
    }

    private class FakeSource(private val manga: SManga, private val chapters: List<SChapter>) : Source {
        override val id = 1L
        override val name = "Test"
        override val supportsLatest = false
        override suspend fun getPopularManga(page: Int) = MangasPage(listOf(manga), false)
        override suspend fun getLatestUpdates(page: Int) = getPopularManga(page)
        override suspend fun getSearchManga(page: Int, query: String, filters: FilterList) = getPopularManga(page)
        override suspend fun getMangaUpdate(
            manga: SManga,
            chapters: List<SChapter>,
            fetchDetails: Boolean,
            fetchChapters: Boolean,
        ) = SMangaUpdate(this.manga, this.chapters)
        override suspend fun getPageList(chapter: SChapter) = emptyList<Page>()
    }
}
