package app.kuchie.reader

import java.util.zip.GZIPInputStream
import kotlin.math.abs
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * The page in resources/clean was cleaned by PageCleaner in ios/Runner/PageCleanBridge.swift: a
 * bubble, a caption box, letters over art, a title on a splash of colour, a borderless caption and
 * a dark bubble cut off by the page's edge. Android has to come to the same result.
 */
class PageCleanerTest {

    private fun resource(name: String) = javaClass.getResourceAsStream("/clean/$name")!!
    private fun pixels(name: String) = GZIPInputStream(resource(name)).use { it.readBytes() }
    private fun numbers(text: String) = text.split(',').filter(String::isNotEmpty).map(String::toDouble)

    private val lines = resource("case.txt").bufferedReader().readLines()
    private fun lines(kind: String) = lines.filter { it.startsWith("$kind ") }.map { it.substringAfter(' ') }
    private fun fields(line: String) = line.split(' ').associate { it.substringBefore('=') to it.substringAfter('=') }

    @Test
    fun cleansAPageAsOnIphone() {
        val (width, height) = lines("size").single().split(' ').map(String::toInt)
        val page = PageImage(pixels("page.rgba.gz"), width, height)
        val blocks = lines("block").map(::fields).map { block ->
            BlockInput.of(
                mapOf(
                    "r" to numbers(block.getValue("r")),
                    "g" to block.getValue("g").split(';').filter(String::isNotEmpty).map(::numbers),
                    "s" to block.getValue("s").toDoubleOrNull(),
                    "v" to false,
                ),
                width,
                height,
            )!!
        }
        val patches = ArrayList<Box>()
        val started = System.nanoTime()
        val result = PageCleaner(page, redrawer = null) { box, n ->
            patches += box
            "patch-$n.png"
        }.run(blocks)
        println("cleaned in ${(System.nanoTime() - started) / 1_000_000} ms")

        val got = result["blocks"] as List<*>
        val expected = lines("expect").map(::fields)
        assertEquals(expected.size, got.size)
        for ((n, pair) in expected.zip(got).withIndex()) {
            val (want, block) = pair.first to pair.second as Map<*, *>
            assertEquals("block $n", want.keys, block.keys)
            for ((key, value) in want) {
                val name = "block $n: $key"
                when (key) {
                    "flat", "erased", "onTone", "rough" -> assertEquals(name, value.toBoolean(), block[key])
                    "ink", "rim", "paper" -> assertColour(name, value.toLong(), block[key] as Long)
                    "weight" -> assertEquals(name, value.toDouble(), block[key] as Double, .001)
                    else -> assertShares(name, numbers(value), block[key] as List<*>)
                }
            }
        }
        val wantedPatches = lines("patch")
        val gotPatches = result["patches"] as List<*>
        assertEquals(wantedPatches.size, gotPatches.size)
        for ((want, patch) in wantedPatches.zip(gotPatches)) {
            assertShares("patch", numbers(want), (patch as Map<*, *>)["r"] as List<*>)
        }

        val cleaned = pixels("cleaned.rgba.gz")
        val different = page.px.indices.count { abs((page.px[it].toInt() and 0xFF) - (cleaned[it].toInt() and 0xFF)) > 2 }
        assertTrue("$different values differ", different < page.px.size / 20_000)
    }

    private fun assertColour(name: String, want: Long, got: Long) {
        for (shift in listOf(24, 16, 8, 0)) {
            assertEquals(name, (want shr shift and 0xFF).toDouble(), (got shr shift and 0xFF).toDouble(), 2.0)
        }
    }

    private fun assertShares(name: String, want: List<Double>, got: List<*>) {
        assertEquals(want.size, got.size)
        for ((a, b) in want.zip(got)) assertEquals(name, a, b as Double, .004)
    }

    @Test
    fun paintsOverWhatIsInALettersBox() {
        // A dot off centre on white paper, read as a letter, leaves nothing behind.
        val page = PageImage(ByteArray(60 * 60 * 4) { -1 }, 60, 60)
        for (y in 28..31) for (x in 20..23) page.set(y * 60 + x, 0, 0, 0)
        val block = BlockInput(Box(18, 26, 26, 34), listOf(Box(18, 26, 26, 34)), 6.0, false)
        PageCleaner(page, null) { _, _ -> null }.run(listOf(block))
        assertTrue(page.px.all { it.toInt() == -1 })
    }
}
