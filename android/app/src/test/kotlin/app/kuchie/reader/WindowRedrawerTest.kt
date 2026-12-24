package app.kuchie.reader

import java.nio.FloatBuffer
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** What goes into the drawing model and what comes back onto the page, without the model. */
class WindowRedrawerTest {

    private val side = PageCleaner.WINDOW
    private val plane = side * side

    private fun page(width: Int, height: Int, colour: (Int, Int) -> Triple<Int, Int, Int>): PageImage {
        val page = PageImage(ByteArray(width * height * 4) { -1 }, width, height)
        for (y in 0 until height) for (x in 0 until width) {
            val (r, g, b) = colour(x, y)
            page.set(y * width + x, r, g, b)
        }
        return page
    }

    @Test
    fun `only the letters' pixels change, to what the model drew`() {
        val page = page(700, 600) { x, y -> Triple(x % 200, y % 200, 90) }
        val before = page.px.copyOf()
        val window = Box(100, 50, 100 + side, 50 + side)
        val mask = ByteArray(700 * 600)
        val letters = listOf(100 to 50, 340 to 211, 611 to 561)
        for ((x, y) in letters) mask[y * 700 + x] = 1
        var holes = 0
        val redrawer = WindowRedrawer(page, 10) { image, hole ->
            // The page as it is, and 0 where letters were, as the model wants it.
            assertEquals(340f % 200, image.get((211 - 50) * side + 340 - 100), 0f)
            assertEquals(11f, image.get(plane + (211 - 50) * side + 340 - 100), 0f)
            for (i in 0 until plane) if (hole.get(i) == 0f) holes++ else assertEquals(255f, hole.get(i), 0f)
            FloatBuffer.wrap(FloatArray(plane * 3) { listOf(10f, 20.6f, 300f)[it / plane] })
        }

        assertTrue(redrawer.redraw(page, window, mask))

        assertEquals(letters.size, holes)
        for ((x, y) in letters) {
            val i = y * 700 + x
            assertEquals(listOf(10, 21, 255), listOf(page.red(i), page.green(i), page.blue(i)))
            page.set(i, before[i * 4].toInt() and 255, before[i * 4 + 1].toInt() and 255, before[i * 4 + 2].toInt() and 255)
        }
        assertArrayEquals(before, page.px)
        assertTrue(mask.all { it.toInt() == 0 })
    }

    @Test
    fun `a panel smaller than the model's square is stretched to it and back`() {
        val page = page(128, 256) { x, _ -> Triple(x, 200 - x, 40) }
        val mask = ByteArray(128 * 256)
        for (y in 100 until 110) for (x in 30 until 60) mask[y * 128 + x] = 1
        // Hands the page back as it came: every pixel ends where it began.
        val redrawer = WindowRedrawer(page, 10) { image, _ -> image }

        redrawer.redraw(page, Box(0, 0, 128, 256), mask)

        for (x in 30 until 60) assertEquals(x.toDouble(), page.red(105 * 128 + x).toDouble(), 1.0)
    }

    @Test
    fun `a page without colour gets none from the model`() {
        val page = page(600, 600) { x, y -> ((x + y) % 256).let { Triple(it, it, it) } }
        val mask = ByteArray(600 * 600).also { it[5 * 600 + 5] = 1 }
        val redrawer = WindowRedrawer(page, 10) { _, _ ->
            FloatBuffer.wrap(FloatArray(plane * 3) { listOf(200f, 100f, 50f)[it / plane] })
        }

        redrawer.redraw(page, Box(0, 0, side, side), mask)

        val i = 5 * 600 + 5
        assertEquals(listOf(124, 124, 124), listOf(page.red(i), page.green(i), page.blue(i)))
    }
}
