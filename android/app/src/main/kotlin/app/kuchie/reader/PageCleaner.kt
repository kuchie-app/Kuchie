package app.kuchie.reader

import kotlin.math.abs
import kotlin.math.cbrt
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sqrt

/*
 * Erases a page's original lettering, so the translation can be set as if it were the original.
 * The same steps and numbers as PageCleaner in ios/Runner/PageCleanBridge.swift: a change to one
 * belongs in both. No Android classes in here, so it runs in plain unit tests.
 */

/** Half away from zero, as Swift rounds. */
private fun rounded(value: Double): Int = if (value < 0) -floor(.5 - value).toInt() else floor(value + .5).toInt()

/** A page's pixels, RGBA, four bytes each. */
class PageImage(val px: ByteArray, val width: Int, val height: Int) {
    fun red(i: Int) = px[i * 4].toInt() and 0xFF
    fun green(i: Int) = px[i * 4 + 1].toInt() and 0xFF
    fun blue(i: Int) = px[i * 4 + 2].toInt() and 0xFF

    fun gray(x: Int, y: Int): Int {
        val i = y * width + x
        return (red(i) * 299 + green(i) * 587 + blue(i) * 114) / 1000
    }

    fun set(i: Int, r: Int, g: Int, b: Int) {
        px[i * 4] = r.toByte()
        px[i * 4 + 1] = g.toByte()
        px[i * 4 + 2] = b.toByte()
    }
}

/** Pixel rectangle, half open: x0 until x1, y0 until y1. */
data class Box(val x0: Int, val y0: Int, val x1: Int, val y1: Int) {
    val w get() = x1 - x0
    val h get() = y1 - y0
    val isEmpty get() = w <= 0 || h <= 0

    fun inflated(d: Double, page: PageImage): Box {
        val n = rounded(d)
        return Box(max(0, x0 - n), max(0, y0 - n), min(page.width, x1 + n), min(page.height, y1 + n))
    }

    fun union(o: Box) = Box(min(x0, o.x0), min(y0, o.y0), max(x1, o.x1), max(y1, o.y1))
    fun intersects(o: Box) = x0 < o.x1 && o.x0 < x1 && y0 < o.y1 && o.y0 < y1
}

class BlockInput(
    val rect: Box,
    val letters: List<Box>,
    /** Letter height in pixels, if the reader measured it. */
    val letterSize: Double?,
    val vertical: Boolean,
) {
    companion object {
        fun of(map: Map<*, *>, width: Int, height: Int): BlockInput? {
            fun box(value: Any?): Box? {
                val v = when (value) {
                    is DoubleArray -> value.toList()
                    is List<*> -> value.map { (it as? Number)?.toDouble() ?: return null }
                    else -> return null
                }
                if (v.size != 4) return null
                return Box(
                    max(0, floor(v[0] * width).toInt()),
                    max(0, floor(v[1] * height).toInt()),
                    min(width, kotlin.math.ceil((v[0] + v[2]) * width).toInt()),
                    min(height, kotlin.math.ceil((v[1] + v[3]) * height).toInt()),
                ).takeUnless(Box::isEmpty)
            }
            return BlockInput(
                rect = box(map["r"]) ?: return null,
                letters = (map["g"] as? List<*>).orEmpty().mapNotNull(::box),
                letterSize = (map["s"] as? Number)?.let { it.toDouble() * height },
                vertical = map["v"] == true,
            )
        }
    }
}

/** One colour in CIE Lab on OpenCV's 8-bit scale (L 0-255, a and b offset by 128). */
class Lab(val l: Float, val a: Float, val b: Float) {
    fun distance(o: Lab) = distance(l, a, b, o)
}

private fun distance(l: Float, a: Float, b: Float, o: Lab): Float {
    val x = l - o.l
    val y = a - o.a
    val z = b - o.b
    return sqrt(x * x + y * y + z * z)
}

/** Many colours, a plane each: an object per pixel would keep a small phone busy collecting them. */
private class Labs(val size: Int) {
    val l = FloatArray(size)
    val a = FloatArray(size)
    val b = FloatArray(size)

    fun distance(i: Int, o: Lab) = distance(l[i], a[i], b[i], o)
    operator fun get(i: Int) = Lab(l[i], a[i], b[i])

    fun set(i: Int, red: Int, green: Int, blue: Int) = Colour.lab(red, green, blue) { l, a, b ->
        this.l[i] = l
        this.a[i] = a
        this.b[i] = b
    }
}

private object Colour {
    private val linear = FloatArray(256) {
        val c = it / 255.0
        (if (c <= 0.04045) c / 12.92 else ((c + 0.055) / 1.055).pow(2.4)).toFloat()
    }

    // The cube root by table: this runs for every pixel around every text.
    private const val STEPS = 8192
    private val curve = FloatArray(STEPS + 2) { curve(it / STEPS.toDouble()).toFloat() }
    private fun curve(t: Double) = if (t > 0.008856) cbrt(t) else 7.787 * t + 16.0 / 116

    fun f(t: Float): Float {
        val at = t * STEPS
        val i = at.toInt()
        if (i >= STEPS) return cbrt(t)
        return curve[i] + (curve[i + 1] - curve[i]) * (at - i)
    }

    inline fun lab(r: Int, g: Int, b: Int, use: (Float, Float, Float) -> Unit) {
        val red = linear[r]
        val green = linear[g]
        val blue = linear[b]
        val x = (0.412453f * red + 0.357580f * green + 0.180423f * blue) / 0.950456f
        val y = 0.212671f * red + 0.715160f * green + 0.072169f * blue
        val z = (0.019334f * red + 0.119193f * green + 0.950227f * blue) / 1.088754f
        val fy = f(y)
        val light = if (y > 0.008856f) 116 * fy - 16 else 903.3f * y
        use(light * 255 / 100, 500 * (f(x) - fy) + 128, 200 * (fy - f(z)) + 128)
    }

    fun lab(r: Int, g: Int, b: Int): Lab {
        lab(r, g, b) { l, a, bb -> return Lab(l, a, bb) }
        error("unreachable")
    }

    fun lab(argb: Int) = lab(argb shr 16 and 0xFF, argb shr 8 and 0xFF, argb and 0xFF)

    fun argb(r: Float, g: Float, b: Float): Int {
        fun c(v: Float) = rounded(v.toDouble()).coerceIn(0, 255)
        return (0xFF shl 24) or (c(r) shl 16) or (c(g) shl 8) or c(b)
    }
}

/** A binary mask over a crop, one byte per pixel. */
private class Mask(val w: Int, val h: Int, val v: ByteArray = ByteArray(w * h)) {
    val count get() = v.sumOf { it.toInt() }
    val any get() = v.any { it == ON }

    operator fun get(i: Int) = v[i] == ON
    fun set(i: Int) {
        v[i] = ON
    }

    fun clear(i: Int) {
        v[i] = 0
    }

    /** Square dilation of side [size] (odd), as two running windows. */
    fun dilated(size: Int): Mask {
        val r = size / 2
        if (r <= 0) return Mask(w, h, v.copyOf())
        val rows = Mask(w, h)
        spread(v, rows.v, lines = h, length = w, step = 1, next = w, r = r)
        val out = Mask(w, h)
        spread(rows.v, out.v, lines = w, length = h, step = w, next = 1, r = r)
        return out
    }

    private fun spread(from: ByteArray, to: ByteArray, lines: Int, length: Int, step: Int, next: Int, r: Int) {
        for (line in 0 until lines) {
            val start = line * next
            // How far the pixels set so far reach, going along the line and coming back.
            var reach = -1
            for (n in 0 until length) {
                if (from[start + n * step] == ON) reach = n + r
                if (n <= reach) to[start + n * step] = ON
            }
            reach = length
            for (n in length - 1 downTo 0) {
                if (from[start + n * step] == ON) reach = n - r
                if (n >= reach) to[start + n * step] = ON
            }
        }
    }

    /** Square erosion of side [size] (odd): what a [size] square fits in. */
    fun eroded(size: Int): Mask = inverted().dilated(size).inverted()

    private fun inverted() = Mask(w, h, ByteArray(v.size) { (1 - v[it]).toByte() })

    infix fun and(o: Mask) = Mask(w, h, ByteArray(v.size) { if (v[it] == ON && o.v[it] == ON) ON else 0 })

    private companion object {
        const val ON: Byte = 1
    }
}

private class IntStack {
    private var items = IntArray(1024)
    var size = 0
        private set

    fun push(i: Int) {
        if (size == items.size) items = items.copyOf(size * 2)
        items[size++] = i
    }

    fun pop() = items[--size]
    operator fun get(n: Int) = items[n]
    fun clear() {
        size = 0
    }
}

private class Floats {
    private var items = FloatArray(1024)
    var size = 0
        private set

    fun add(value: Float) {
        if (size == items.size) items = items.copyOf(size * 2)
        items[size++] = value
    }

    fun median(): Float {
        if (size == 0) return 0f
        items.sort(0, size)
        return items[size / 2]
    }
}

/** Redraws art where letters were: [mask] says which pixels of [window] are gone. */
interface ArtRedrawer {
    val maxWindows: Int
    fun redraw(page: PageImage, window: Box, mask: ByteArray): Boolean
}

class PageCleaner(
    private val page: PageImage,
    private val redrawer: ArtRedrawer?,
    private val writePatch: (Box, Int) -> String?,
) {
    /** Rows that are all one tone across the page (gutters), found once. */
    private val gutterRows by lazy { BooleanArray(page.height) { y -> uniform(page.width) { page.gray(it, y) } } }

    private class Work(val input: BlockInput, val lh: Double, val box: Box) {
        var flat = false
        var ink = 0xFF141414.toInt()
        var rim = -1
        var paper = -1
        var erased = false

        /** The letters sat on a patch of one colour on plain paper (a title over a splash). */
        var onTone = false

        /** Brush letters, dry streaks through their strokes. */
        var rough = false

        /** The letters' stroke width as a share of their height, if measured. */
        var weight: Double? = null

        /** Art letters still to redraw, in page pixels. */
        val art = IntStack()
    }

    fun run(blocks: List<BlockInput>): Map<String, Any> {
        var artMask: ByteArray? = null
        val works = blocks.map { input ->
            classify(input).also { work ->
                if (work.flat) {
                    work.erased = true
                } else if (redrawer != null) {
                    val mask = artMask ?: ByteArray(page.width * page.height).also { artMask = it }
                    for (n in 0 until work.art.size) mask[work.art[n]] = 1
                }
            }
        }
        var windows = 0
        val mask = artMask
        if (redrawer != null && mask != null) {
            for (work in works) {
                if (work.flat) continue
                windows = inpaint(work, mask, redrawer, windows)
                work.erased = (0 until work.art.size).all { mask[work.art[it]].toInt() == 0 }
            }
        }
        val patches = patches(works.filter { it.erased }.map { it.box.inflated(12.0, page) })
        return mapOf(
            "width" to page.width,
            "height" to page.height,
            "windows" to windows,
            "blocks" to works.map { work ->
                buildMap {
                    put("flat", work.flat)
                    put("ink", work.ink.toLong() and 0xFFFFFFFFL)
                    put("rim", work.rim.toLong() and 0xFFFFFFFFL)
                    put("paper", work.paper.toLong() and 0xFFFFFFFFL)
                    put("erased", work.erased)
                    work.weight?.let { put("weight", it) }
                    if (work.onTone) put("onTone", true)
                    if (work.rough) put("rough", true)
                    if (work.flat) {
                        insideOf(work)?.let { (inside, wide) ->
                            put("inside", shares(inside))
                            if (wide != null && wide.w > inside.w) put("wide", shares(wide))
                        }
                    }
                }
            },
            "patches" to patches,
        )
    }

    private fun shares(b: Box): List<Double> {
        val w = page.width.toDouble()
        val h = page.height.toDouble()
        return listOf(b.x0 / w, b.y0 / h, b.w / w, b.h / h)
    }

    // The inside of a bubble

    /**
     * The empty inside of the bubble around a flat block, once its text is gone: the paper flooded
     * out from the text up to the bubble's outline, and the largest box of the bubble's shape that
     * fits in it. Null when the paper runs on with no outline (a borderless caption, a white page).
     * The second is the largest box of the text's own shape, grown from its middle: wider than the
     * first in a tall oval around wide text.
     */
    private fun insideOf(work: Work): Pair<Box, Box?>? {
        val rect = work.input.rect
        val area = rect.inflated(max(rect.w, rect.h) * 1.5, page)
        val w = area.w
        val h = area.h
        if (w <= 2 || h <= 2) return null
        val paper = Colour.lab(work.paper)
        // 0 not looked at, 1 the bubble's paper, 2 something else.
        val state = ByteArray(w * h)
        val stack = IntStack()
        fun visit(i: Int) {
            if (state[i].toInt() != 0) return
            val p = (area.y0 + i / w) * page.width + area.x0 + i % w
            val on = Colour.lab(page.red(p), page.green(p), page.blue(p)).distance(paper) < 14
            state[i] = if (on) 1 else 2
            if (on) stack.push(i)
        }
        // Flooded from the words, not the text's whole box: a box around lens-shaped text reaches
        // past the outline into a bubble beside it.
        for (seed in work.input.letters.ifEmpty { listOf(rect) }) {
            for (y in max(seed.y0, area.y0) until min(seed.y1, area.y1)) {
                for (x in max(seed.x0, area.x0) until min(seed.x1, area.x1)) {
                    visit((y - area.y0) * w + (x - area.x0))
                }
            }
        }
        var filled = 0
        var sx = 0L
        var sy = 0L
        var bx0 = w
        var by0 = h
        var bx1 = 0
        var by1 = 0
        while (stack.size > 0) {
            val i = stack.pop()
            val x = i % w
            val y = i / w
            filled++
            sx += x
            sy += y
            bx0 = min(bx0, x)
            by0 = min(by0, y)
            bx1 = max(bx1, x + 1)
            by1 = max(by1, y + 1)
            // Paper reaching the edge of the search runs on: no outline holds it. The page's own
            // edge holds a bubble cut off by it.
            if (x == 0 && area.x0 > 0 || y == 0 && area.y0 > 0 ||
                x == w - 1 && area.x1 < page.width || y == h - 1 && area.y1 < page.height
            ) {
                return null
            }
            if (x > 0) visit(i - 1)
            if (x < w - 1) visit(i + 1)
            if (y > 0) visit(i - w)
            if (y < h - 1) visit(i + w)
        }
        if (filled == 0) return null
        // Pixels outside the paper, summed over areas, to test boxes quickly.
        val holes = IntArray((w + 1) * (h + 1))
        for (y in 0 until h) {
            var row = 0
            for (x in 0 until w) {
                if (state[y * w + x].toInt() != 1) row++
                holes[(y + 1) * (w + 1) + x + 1] = holes[y * (w + 1) + x + 1] + row
            }
        }
        fun holesIn(x0: Int, y0: Int, x1: Int, y1: Int) =
            holes[y1 * (w + 1) + x1] - holes[y0 * (w + 1) + x1] - holes[y1 * (w + 1) + x0] + holes[y0 * (w + 1) + x0]

        // Grown from the paper's centre in the bubble's proportions; a few stray dots (a missed
        // accent, noise) do not stop it.
        fun grow(cx: Double, cy: Double, hx: Double, hy: Double, from: Double, to: Double): Box? {
            fun box(s: Double) = Box(
                max(0, (cx - hx * s).toInt()),
                max(0, (cy - hy * s).toInt()),
                min(w, (cx + hx * s).toInt() + 1),
                min(h, (cy + hy * s).toInt() + 1),
            )

            fun fits(s: Double): Boolean {
                val b = box(s)
                val size = b.w * b.h
                if (size <= 0 || holesIn(b.x0, b.y0, b.x1, b.y1) > size * 0.02) return false
                // Its corners on the paper too: in a round bubble the box stays inside the curve,
                // so lettering in it never touches the outline.
                val c = max(1, min(b.w, b.h) / 16)
                fun corner(x: Int, y: Int) = holesIn(x, y, x + c, y + c) * 2 <= c * c
                return corner(b.x0, b.y0) && corner(b.x1 - c, b.y0) &&
                    corner(b.x0, b.y1 - c) && corner(b.x1 - c, b.y1 - c)
            }
            var low = from
            var high = to
            if (!fits(low)) return null
            repeat(10) {
                val mid = (low + high) / 2
                if (fits(mid)) low = mid else high = mid
            }
            return box(low)
        }
        val tx = (rect.x0 + rect.x1) / 2.0 - area.x0
        val ty = (rect.y0 + rect.y1) / 2.0 - area.y0
        val wide = grow(tx, ty, rect.w / 2.0, rect.h / 2.0, from = 0.5, to = 4.0)
        var found = grow(
            sx.toDouble() / filled, sy.toDouble() / filled,
            (bx1 - bx0) / 2.0, (by1 - by0) / 2.0,
            from = 0.2, to = 1.0,
        )
        // Bubbles joined into one shape share their paper: grown from the middle of all of it, the
        // box lands in another lobe. Then it grows from this text's own middle instead.
        val holdsText = found != null && found.x0 <= tx && tx <= found.x1 && found.y0 <= ty && ty <= found.y1
        if (!holdsText) found = wide ?: found
        fun onPage(b: Box) = Box(area.x0 + b.x0, area.y0 + b.y0, area.x0 + b.x1, area.y0 + b.y1)
        return onPage(found ?: return null) to wide?.let(::onPage)
    }

    // One block: what it is, and erasing it

    private fun labCrop(box: Box): Labs {
        val out = Labs(box.w * box.h)
        for (y in 0 until box.h) {
            for (x in 0 until box.w) {
                val p = (box.y0 + y) * page.width + box.x0 + x
                out.set(y * box.w + x, page.red(p), page.green(p), page.blue(p))
            }
        }
        return out
    }

    private fun onPage(box: Box, i: Int) = (box.y0 + i / box.w) * page.width + box.x0 + i % box.w

    private class Paper(val lab: Lab, val red: Float, val green: Float, val blue: Float)

    /** The most common lightness, its median colour, and the median RGB of those same pixels. */
    private fun paperOf(lab: Labs, box: Box): Paper {
        fun bin(i: Int) = (lab.l[i].toInt() / 4).coerceIn(0, 63)
        val histogram = IntArray(64)
        for (i in 0 until lab.size) histogram[bin(i)]++
        var peak = 0
        for (i in histogram.indices) if (histogram[i] > histogram[peak]) peak = i
        val found = Array(6) { Floats() }
        val step = max(1, lab.size / 40_000)
        for (i in 0 until lab.size step step) {
            if (bin(i) != peak) continue
            found[0].add(lab.l[i])
            found[1].add(lab.a[i])
            found[2].add(lab.b[i])
            val p = onPage(box, i)
            found[3].add(page.red(p).toFloat())
            found[4].add(page.green(p).toFloat())
            found[5].add(page.blue(p).toFloat())
        }
        val (l, a, b) = found.map(Floats::median)
        return Paper(Lab(l, a, b), found[3].median(), found[4].median(), found[5].median())
    }

    /** Letter height from the rows (columns for vertical text) that hold ink. */
    private fun measureLetters(input: BlockInput): Double {
        val box = input.rect
        val lab = labCrop(box)
        val paper = paperOf(lab, box).lab
        val along = if (input.vertical) box.w else box.h
        val across = if (input.vertical) box.h else box.w
        val runs = ArrayList<Int>()
        var run = 0
        for (i in 0..along) {
            val ink = i < along && (0 until across).any { j ->
                lab.distance(if (input.vertical) j * box.w + i else i * box.w + j, paper) > 18
            }
            if (ink) {
                run++
            } else if (run > 0) {
                runs += run
                run = 0
            }
        }
        val tall = runs.filter { it >= 3 }.sorted()
        return if (tall.isEmpty()) min(box.w, box.h).toDouble() else tall[tall.size / 2].toDouble()
    }

    private fun lettersMask(input: BlockInput, box: Box, margin: Double): Mask {
        val mask = Mask(box.w, box.h)
        for (letter in input.letters.ifEmpty { listOf(input.rect) }) {
            val b = letter.inflated(margin, page)
            for (y in max(b.y0, box.y0) until min(b.y1, box.y1)) {
                for (x in max(b.x0, box.x0) until min(b.x1, box.x1)) {
                    mask.set((y - box.y0) * box.w + (x - box.x0))
                }
            }
        }
        return mask
    }

    private fun classify(input: BlockInput): Work {
        val lh = max(4.0, input.letterSize ?: measureLetters(input))
        val box = input.rect.inflated(lh * 0.3, page)
        val work = Work(input, lh, box)
        val lab = labCrop(box)
        val all = 0 until lab.size
        val paperFound = paperOf(lab, box)
        val paper = paperFound.lab
        work.paper = Colour.argb(paperFound.red, paperFound.green, paperFound.blue)

        val off = Mask(box.w, box.h)
        for (i in all) if (lab.distance(i, paper) > 18) off.set(i)
        val between = off.dilated(max(3, (lh * 0.15).toInt()) or 1)
        var free = 0
        var calmCount = 0
        for (i in all) {
            if (between[i]) continue
            free++
            if (lab.distance(i, paper) < 12) calmCount++
        }
        val calm = if (free > lab.size / 5) calmCount.toDouble() / free else 0.0

        // A bubble's paper runs on past the text unchanged; a floor or sky that only looks plain
        // between outlined letters does not.
        val ring = box.inflated(max(3.0, lh * 0.3), page)
        val around = Array(3) { Floats() }
        val ringStep = max(1, ring.w * ring.h / 30_000)
        var k = 0
        for (y in ring.y0 until ring.y1) {
            for (x in ring.x0 until ring.x1) {
                if (x >= box.x0 && x < box.x1 && y >= box.y0 && y < box.y1) continue
                if (++k % ringStep != 0) continue
                val p = y * page.width + x
                Colour.lab(page.red(p), page.green(p), page.blue(p)) { l, a, b ->
                    around[0].add(l)
                    around[1].add(a)
                    around[2].add(b)
                }
            }
        }
        val seen = around[0].size > 0
        val ringPaper = Lab(around[0].median(), around[1].median(), around[2].median())
        work.flat = calm > 0.93 && seen && ringPaper.distance(paper) < 3.5

        var mask = Mask(box.w, box.h)
        var keep = Mask(box.w, box.h)
        var strokes: Mask? = null
        if (work.flat) {
            // On plain paper anything off it near the words goes, faint anti-aliasing included: a
            // ghost of a letter shows on flat paper.
            val faint = Mask(box.w, box.h)
            for (i in all) if (lab.distance(i, paper) > 10) faint.set(i)
            val tight = lettersMask(input, box, lh * 0.1)
            val near = lettersMask(input, box, lh * 0.3)
            val (kept, whole) = outlines(faint, box, tight)
            keep = kept
            mask = faint and near
            for (i in all) if (keep[i]) mask.clear(i)
            // Letters over a tone that is not the paper (grey beside dark hair, a splash of colour
            // under a title) would leave a block of paper colour in their boxes: the art's way
            // redraws them instead. Only a thick patch counts: an outline, or letters fused to it,
            // are lines that an erosion wipes out.
            val size = max(9, (lh * 0.35).toInt()) or 1
            val most = lh * lh * 0.4
            if ((whole.eroded(size) and tight).count > most) {
                work.flat = false
            } else if (faint.count > most) {
                val thick = faint.eroded(size) and tight
                val count = thick.count
                if (count > most) {
                    // A patch of its own under the letters, not art running on past them: the
                    // letters are the colour that is neither paper nor patch. With no such colour
                    // (a black shape among black letters) the block stays plain.
                    val tone = Array(3) { Floats() }
                    val step = max(1, count / 20_000)
                    var n = 0
                    for (i in all) {
                        if (!thick[i] || ++n % step != 0) continue
                        tone[0].add(lab.l[i])
                        tone[1].add(lab.a[i])
                        tone[2].add(lab.b[i])
                    }
                    val patch = Lab(tone[0].median(), tone[1].median(), tone[2].median())
                    strokes = lettersOver(patch, paper, lab, near, lh)
                    work.flat = strokes == null
                    work.onTone = strokes != null
                }
            }
            if (!work.flat) keep = Mask(box.w, box.h)
        }
        if (!work.flat) mask = strokes ?: (glyphMask(lab, box, lh) and lettersMask(input, box, lh * 0.15))
        inkAndRim(work, lab, mask, box, paper)
        work.weight = strokeWeight(lab, mask, work, paper)
        if (work.onTone) {
            // Dry streaks split each brush stroke into thin runs; closed over them, the strokes
            // have the brush's width.
            val c = max(3, (lh * 0.08).toInt()) or 1
            val raw = middleRun(mask)
            val closed = middleRun(mask.dilated(c).eroded(c))
            if (raw != null && closed != null) {
                work.weight = closed / lh
                work.rough = closed > raw * 1.5
            }
        }

        if (work.flat) {
            val halo = mask.dilated(max(13, (lh * 0.3).toInt()) or 1)
            val erase = mask.dilated(5)
            // JPEG ringing and soft edges reach a few pixels past the strokes, barely off the
            // paper: left there they trace the old letters in grey.
            for (i in all) if (!erase[i] && halo[i] && lab.distance(i, paper) < 16) erase.set(i)
            // The bubble's outline and the art past it stay, however near.
            for (i in all) if (keep[i]) erase.clear(i)
            val red = rounded(paperFound.red.toDouble())
            val green = rounded(paperFound.green.toDouble())
            val blue = rounded(paperFound.blue.toDouble())
            for (i in all) if (erase[i]) page.set(onPage(box, i), red, green, blue)
        } else {
            val erase = mask.dilated(min(11, max(5, (lh * 0.25).toInt())) or 1)
            for (i in all) if (erase[i]) work.art.push(onPage(box, i))
        }
        return work
    }

    /** How far a colour is from every blend of [a] and [b]: small for either, or a soft edge. */
    private fun offBlend(lab: Labs, i: Int, a: Lab, b: Lab): Float {
        val dl = b.l - a.l
        val da = b.a - a.a
        val db = b.b - a.b
        val length = dl * dl + da * da + db * db
        val t = if (length > 0) {
            (((lab.l[i] - a.l) * dl + (lab.a[i] - a.a) * da + (lab.b[i] - a.b) * db) / length).coerceIn(0f, 1f)
        } else {
            0f
        }
        val x = lab.l[i] - (a.l + dl * t)
        val y = lab.a[i] - (a.a + da * t)
        val z = lab.b[i] - (a.b + db * t)
        return sqrt(x * x + y * y + z * z)
    }

    /**
     * Letters over a patch of one colour on plain paper: the colour that is neither, with its soft
     * edges into either. Null when no such colour stands out.
     */
    private fun lettersOver(patch: Lab, paper: Lab, lab: Labs, within: Mask, lh: Double): Mask? {
        val found = Array(3) { Floats() }
        for (i in 0 until lab.size) {
            if (!within[i] || offBlend(lab, i, paper, patch) <= 50) continue
            found[0].add(lab.l[i])
            found[1].add(lab.a[i])
            found[2].add(lab.b[i])
        }
        if (found[0].size <= lh * lh * 0.1) return null
        val ink = Lab(found[0].median(), found[1].median(), found[2].median())
        val mask = Mask(within.w, within.h)
        for (i in 0 until lab.size) {
            if (within[i] && offBlend(lab, i, paper, patch) > 24 &&
                min(offBlend(lab, i, ink, paper), offBlend(lab, i, ink, patch)) < 16
            ) {
                mask.set(i)
            }
        }
        return mask
    }

    /**
     * What is off the paper but no letter: shapes that run out of the crop (an outline, the art
     * past it) or lie mostly outside the letters' own boxes, widened by one pixel so anti-aliasing
     * beside an outline stays too. Inside a letter's own box nothing is kept: a letter touching the
     * outline still goes. The second is those shapes as found, letter boxes and all.
     */
    private fun outlines(off: Mask, box: Box, tight: Mask): Pair<Mask, Mask> {
        val w = off.w
        val h = off.h
        val seen = Mask(w, h)
        val keep = Mask(w, h)
        val whole = Mask(w, h)
        val stack = IntStack()
        val members = IntStack()
        // A side on the page's own edge is no way out: letters may sit there.
        val openLeft = box.x0 > 0
        val openTop = box.y0 > 0
        val openRight = box.x1 < page.width
        val openBottom = box.y1 < page.height
        for (start in 0 until w * h) {
            if (!off[start] || seen[start]) continue
            seen.set(start)
            stack.push(start)
            members.clear()
            var out = false
            var inside = 0
            while (stack.size > 0) {
                val i = stack.pop()
                members.push(i)
                val x = i % w
                val y = i / w
                if (x == 0 && openLeft || y == 0 && openTop || x == w - 1 && openRight || y == h - 1 && openBottom) {
                    out = true
                }
                if (tight[i]) inside++
                for (ny in max(0, y - 1)..min(h - 1, y + 1)) {
                    for (nx in max(0, x - 1)..min(w - 1, x + 1)) {
                        val j = ny * w + nx
                        if (off[j] && !seen[j]) {
                            seen.set(j)
                            stack.push(j)
                        }
                    }
                }
            }
            if (out || inside * 2 < members.size) {
                for (n in 0 until members.size) {
                    whole.set(members[n])
                    if (!tight[members[n]]) keep.set(members[n])
                }
            }
        }
        if (!keep.any) return keep to whole
        val widened = keep.dilated(3)
        for (i in 0 until w * h) if (tight[i]) widened.clear(i)
        return widened to whole
    }

    /**
     * The letters, pixel by pixel: what stands out from a background estimate wide enough to wipe
     * out the strokes. Weak rims count when they touch a strong stroke, and so do the strokes' own
     * colours near one.
     */
    private fun glyphMask(lab: Labs, box: Box, lh: Double): Mask {
        val w = box.w
        val h = box.h
        val background = medianBackground(box, (lh * 2.2).toInt() or 1)
        val d = FloatArray(w * h) {
            val x = lab.l[it] - background.l[it]
            val y = lab.a[it] - background.a[it]
            val z = lab.b[it] - background.b[it]
            sqrt(x * x + y * y + z * z)
        }
        val lo = d.min()
        val span = max(d.max() - lo, 1e-3f)
        val histogram = IntArray(256)
        val levels = IntArray(w * h) {
            rounded(((d[it] - lo) / span * 255).toDouble()).coerceIn(0, 255).also { level -> histogram[level]++ }
        }
        val t = otsu(histogram, w * h)
        val core = Mask(w, h)
        val mask = Mask(w, h)
        val stack = IntStack()
        for (i in levels.indices) {
            if (levels[i] > t) {
                core.set(i)
                mask.set(i)
                stack.push(i)
            }
        }
        // Weak pixels joined to a core pixel, corners included.
        while (stack.size > 0) {
            val i = stack.pop()
            val x = i % w
            val y = i / w
            for (ny in max(0, y - 1)..min(h - 1, y + 1)) {
                for (nx in max(0, x - 1)..min(w - 1, x + 1)) {
                    val j = ny * w + nx
                    if (levels[j] > t * 0.45 && !mask[j]) {
                        mask.set(j)
                        stack.push(j)
                    }
                }
            }
        }
        // Rims are a few pixels, whatever the letter size.
        val s = min(9, max(3, (lh * 0.25).toInt())) or 1
        val near = mask and core.dilated(s)
        val strokes = (0 until w * h).filter { core[it] }.toIntArray()
        if (strokes.size > 50) {
            val (first, second) = kmeans2(lab, strokes)
            val nearCore = core.dilated(s * 2 + 1)
            for (i in 0 until lab.size) {
                if (nearCore[i] && !near[i] && min(lab.distance(i, first), lab.distance(i, second)) < 22) near.set(i)
            }
        }
        return near
    }

    /**
     * A per-channel median filter of [kernel] over the crop, computed on a smaller copy (kernel at
     * most 15 there) and scaled back.
     */
    private fun medianBackground(box: Box, kernel: Int): Labs {
        val w = box.w
        val h = box.h
        val k = max(5, min(kernel, (min(w, h) - 1) or 1))
        val f = min(1.0, 15.0 / k)
        val sw = max(1, (w * f).toInt())
        val sh = max(1, (h * f).toInt())
        // Area average down to sw by sh.
        val small = Array(3) { FloatArray(sw * sh) }
        for (sy in 0 until sh) {
            val ya = sy * h / sh
            val yb = max(ya + 1, (sy + 1) * h / sh)
            for (sx in 0 until sw) {
                val xa = sx * w / sw
                val xb = max(xa + 1, (sx + 1) * w / sw)
                var r = 0
                var g = 0
                var b = 0
                for (y in ya until yb) {
                    for (x in xa until xb) {
                        val p = (box.y0 + y) * page.width + box.x0 + x
                        r += page.red(p)
                        g += page.green(p)
                        b += page.blue(p)
                    }
                }
                val n = ((yb - ya) * (xb - xa)).toFloat()
                small[0][sy * sw + sx] = r / n
                small[1][sy * sw + sx] = g / n
                small[2][sy * sw + sx] = b / n
            }
        }
        val sk = max(3, rounded(k * f) or 1)
        val r = sk / 2
        val counts = IntArray(256)
        val filtered = Array(3) { c ->
            FloatArray(sw * sh) { i ->
                val x = i % sw
                val y = i / sw
                counts.fill(0)
                var n = 0
                for (yy in max(0, y - r)..min(sh - 1, y + r)) {
                    for (xx in max(0, x - r)..min(sw - 1, x + r)) {
                        counts[small[c][yy * sw + xx].toInt()]++
                        n++
                    }
                }
                middle(counts, n).toFloat()
            }
        }
        // Bilinear back to w by h, as Lab.
        val out = Labs(w * h)
        for (y in 0 until h) {
            val fy = ((y + 0.5f) * sh / h - 0.5f).coerceIn(0f, (sh - 1).toFloat())
            val y0 = fy.toInt()
            val y1 = min(sh - 1, y0 + 1)
            val ty = fy - y0
            for (x in 0 until w) {
                val fx = ((x + 0.5f) * sw / w - 0.5f).coerceIn(0f, (sw - 1).toFloat())
                val x0 = fx.toInt()
                val x1 = min(sw - 1, x0 + 1)
                val tx = fx - x0
                fun at(c: Int): Int {
                    val plane = filtered[c]
                    val a = plane[y0 * sw + x0] * (1 - tx) + plane[y0 * sw + x1] * tx
                    val b = plane[y1 * sw + x0] * (1 - tx) + plane[y1 * sw + x1] * tx
                    return rounded((a * (1 - ty) + b * ty).toDouble())
                }
                out.set(y * w + x, at(0), at(1), at(2))
            }
        }
        return out
    }

    /** The middle one of [n] values counted in [counts]. */
    private fun middle(counts: IntArray, n: Int): Int {
        var seen = 0
        for (value in 0 until 255) {
            seen += counts[value]
            if (seen * 2 > n) return value
        }
        return 255
    }

    private fun otsu(histogram: IntArray, total: Int): Int {
        var sum = 0.0
        for (i in 0 until 256) sum += i.toDouble() * histogram[i]
        var sumB = 0.0
        var wB = 0.0
        var best = 0.0
        var threshold = 0
        for (i in 0 until 256) {
            wB += histogram[i]
            if (wB == 0.0) continue
            val wF = total - wB
            if (wF == 0.0) break
            sumB += i.toDouble() * histogram[i]
            val apart = sumB / wB - (sum - sumB) / wF
            val between = wB * wF * apart * apart
            if (between > best) {
                best = between
                threshold = i
            }
        }
        return threshold
    }

    /** The centres of two colour groups among the pixels [samples] of [lab]. */
    private fun kmeans2(lab: Labs, samples: IntArray): Pair<Lab, Lab> {
        val step = max(1, samples.size / 20_000)
        fun farthest(from: Lab): Lab {
            var best = samples[0]
            var most = -1f
            for (n in samples.indices step step) {
                val d = lab.distance(samples[n], from)
                if (d > most) {
                    most = d
                    best = samples[n]
                }
            }
            return lab[best]
        }

        class Sum {
            private var l = 0f
            private var a = 0f
            private var b = 0f
            private var n = 0
            fun add(i: Int) {
                l += lab.l[i]
                a += lab.a[i]
                b += lab.b[i]
                n++
            }

            fun mean() = if (n == 0) null else Lab(l / n, a / n, b / n)
        }

        val whole = Sum()
        for (n in samples.indices step step) whole.add(samples[n])
        var first = farthest(whole.mean()!!)
        var second = farthest(first)
        repeat(10) {
            val one = Sum()
            val two = Sum()
            for (n in samples.indices step step) {
                val i = samples[n]
                (if (lab.distance(i, first) <= lab.distance(i, second)) one else two).add(i)
            }
            first = one.mean() ?: first
            second = two.mean() ?: second
        }
        return first to second
    }

    /**
     * The letters' stroke width as a share of their height: the middle run of ink across a row,
     * mostly the upright strokes. Over art an ink pixel is nearer the ink than the outline too.
     * Null with too little ink to say.
     */
    private fun strokeWeight(lab: Labs, mask: Mask, work: Work, paper: Lab): Double? {
        val ink = Colour.lab(work.ink)
        val rim = Colour.lab(work.rim)
        val run = middleRun(mask.w, mask.h) { i ->
            if (!mask[i]) return@middleRun false
            val d = lab.distance(i, ink)
            d < lab.distance(i, paper) && (work.flat || d < lab.distance(i, rim))
        }
        return run?.let { it / work.lh }
    }

    private fun middleRun(mask: Mask) = middleRun(mask.w, mask.h) { mask[it] }

    /** The middle length of the runs across the rows. Null with too few to say. */
    private inline fun middleRun(w: Int, h: Int, on: (Int) -> Boolean): Int? {
        val lengths = IntArray(w + 1)
        var count = 0
        for (y in 0 until h) {
            var run = 0
            for (x in 0..w) {
                if (x < w && on(y * w + x)) {
                    run++
                } else if (run > 0) {
                    lengths[run]++
                    count++
                    run = 0
                }
            }
        }
        if (count < 20) return null
        var seen = 0
        return lengths.indices.first { length ->
            seen += lengths[length]
            seen > count / 2
        }
    }

    /** The letters' colour and their outline's (or the second shade). */
    private fun inkAndRim(work: Work, lab: Labs, mask: Mask, box: Box, paper: Lab) {
        val samples = (0 until mask.w * mask.h).filter { mask[it] }.toIntArray()
        if (samples.size <= 30) return
        val (first, second) = kmeans2(lab, samples)
        val sums = Array(2) { FloatArray(3) }
        val counts = IntArray(2)
        for (i in samples) {
            val p = onPage(box, i)
            val group = if (lab.distance(i, first) <= lab.distance(i, second)) 0 else 1
            sums[group][0] += page.red(p).toFloat()
            sums[group][1] += page.green(p).toFloat()
            sums[group][2] += page.blue(p).toFloat()
            counts[group]++
        }
        // The ink is the group farthest from the paper, if it is not a sliver.
        fun score(group: Int): Float {
            val share = counts[group].toFloat() / samples.size
            return if (share > 0.15f) (if (group == 0) first else second).distance(paper) else -1f
        }

        fun colour(group: Int): Int {
            val n = max(1, counts[group]).toFloat()
            return Colour.argb(sums[group][0] / n, sums[group][1] / n, sums[group][2] / n)
        }
        val ink = if (score(0) >= score(1)) 0 else 1
        work.ink = colour(ink)
        work.rim = colour(1 - ink)
    }

    // Redrawing art

    /** Whether 98.5% of the values are within 12 of their median. */
    private inline fun uniform(count: Int, value: (Int) -> Int): Boolean {
        if (count <= 0) return true
        val histogram = IntArray(256)
        for (i in 0 until count) histogram[value(i)]++
        val median = middle(histogram, count)
        var near = 0
        for (v in max(0, median - 11)..min(255, median + 11)) near += histogram[v]
        return near > count * 0.985
    }

    /**
     * The panel holding [box]: out to the first all-paper row or column (the gutter), so the model
     * never borrows art from the next panel.
     */
    private fun panelOf(box: Box): Box {
        var top = box.y0
        while (top > 0 && !gutterRows[top - 1]) top--
        var bottom = box.y1
        while (bottom < page.height && !gutterRows[bottom]) bottom++
        fun gutter(x: Int) = uniform(bottom - top) { page.gray(x, top + it) }
        var left = box.x0
        while (left > 0 && !gutter(left - 1)) left--
        var right = box.x1
        while (right < page.width && !gutter(right)) right++
        return Box(left, top, right, bottom)
    }

    private fun inpaint(work: Work, mask: ByteArray, redrawer: ArtRedrawer, before: Int): Int {
        if (work.art.size == 0) return before
        var windows = before
        // Everything to redraw, even letters that run past the panel's edge (a column of white
        // paper there passes for a gutter).
        var area: Box? = null
        for (n in 0 until work.art.size) {
            val x = work.art[n] % page.width
            val y = work.art[n] / page.width
            val dot = Box(x, y, x + 1, y + 1)
            area = area?.union(dot) ?: dot
        }
        val all = area!!
        val p = panelOf(all)
        for (ty in all.y0 until max(all.y0 + 1, all.y1) step WINDOW - 2 * PAD) {
            for (tx in all.x0 until max(all.x0 + 1, all.x1) step WINDOW - 2 * PAD) {
                if (windows >= redrawer.maxWindows) return windows
                val y0 = max(p.y0, min(ty - PAD, p.y1 - WINDOW))
                val x0 = max(p.x0, min(tx - PAD, p.x1 - WINDOW))
                val window = Box(x0, y0, min(p.x1, x0 + WINDOW), min(p.y1, y0 + WINDOW))
                if (window.isEmpty) continue
                val any = (window.y0 until window.y1).any { y ->
                    (window.x0 until window.x1).any { x -> mask[y * page.width + x].toInt() == 1 }
                }
                if (!any) continue
                if (!redrawer.redraw(page, window, mask)) return windows
                windows++
            }
        }
        return windows
    }

    // Patches

    /** The cleaned parts of the page, overlapping parts joined, as shares of the page. */
    private fun patches(boxes: List<Box>): List<Map<String, Any>> {
        val joined = ArrayList<Box>()
        for (box in boxes) {
            var merged = box
            while (true) {
                val i = joined.indexOfFirst { it.intersects(merged) }
                if (i < 0) break
                merged = merged.union(joined.removeAt(i))
            }
            joined += merged
        }
        return joined.mapIndexedNotNull { n, box ->
            writePatch(box, n)?.let { mapOf("r" to shares(box), "file" to it) }
        }
    }

    companion object {
        const val WINDOW = 512
        private const val PAD = 48

        /** A page with no colour gets no colour from the model either. */
        fun isGray(page: PageImage): Boolean {
            var spread = 0L
            var seen = 0L
            val step = max(1, sqrt(page.width.toDouble() * page.height / 200_000).toInt())
            for (y in 0 until page.height step step) {
                for (x in 0 until page.width step step) {
                    val i = y * page.width + x
                    val m = (page.red(i) + page.green(i) + page.blue(i)) / 3
                    spread += abs(page.red(i) - m) + abs(page.green(i) - m) + abs(page.blue(i) - m)
                    seen += 3
                }
            }
            return seen == 0L || spread.toDouble() / seen < 4
        }
    }
}
