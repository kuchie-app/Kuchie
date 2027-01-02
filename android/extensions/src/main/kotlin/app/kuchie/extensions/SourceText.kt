package app.kuchie.extensions

import eu.kanade.tachiyomi.source.model.SChapter
import eu.kanade.tachiyomi.source.model.SManga
import java.math.BigDecimal
import java.text.NumberFormat

/*
 * What sources tell since tachiyomix 1.7 and Kuchie has no place of its own for: rating, counts,
 * other titles, links, extra facts, locked chapters. Extensions write it into the description and
 * the chapter name when the app's classes lack those members, as on iPhone. Here the classes have
 * them, since extensions link against them, so Kuchie writes the same text (Keiyoushi's
 * LibConversions and MarkdownDescription).
 */

/** The description with those facts as Markdown, or as it is when there are none. */
internal fun SManga.fullDescription(): String? {
    val stars = rating?.let { rating ->
        val halves = ((rating.score + 4) / 10).coerceIn(0, 10)
        val number = BigDecimal.valueOf(rating.score.toLong(), 1).stripTrailingZeros().toPlainString()
        "★".repeat(halves / 2) + "✬".repeat(halves % 2) + "☆".repeat(5 - (halves + 1) / 2) +
            " $number" + rating.votes?.let { " ($it)" }.orEmpty()
    }
    val format = NumberFormat.getIntegerInstance()
    val counts = listOfNotNull(
        stats.views?.let { "👁 ${format.format(it)}" },
        stats.likes?.let { "♥ ${format.format(it)}" },
        stats.followers?.let { "🔖 ${format.format(it)}" },
    )
    val facts = extraInfo.filterNot { it.label.isBlank() || it.value.isBlank() }
        .map { "**${it.label.escaped()}:** ${it.value.escaped()}" }
    val names = altTitles.map(String::trim)
        .filterNot { it.isEmpty() || it.equals(orNull(::title)?.trim(), ignoreCase = true) }
        .distinct().map { "- ${it.escaped()}" }
    val links = externalLinks.filterNot { it.url.isBlank() }
        .map { "- [${it.label.escaped()}](${it.url.trim().encoded()})" }
    if (stars == null && listOf(counts, facts, names, links).all { it.isEmpty() }) return description

    val story = description?.trim().orEmpty()
    // Without a story between them, the counts and the facts share a line.
    val top = if (story.isEmpty()) counts + facts else counts
    return listOf(
        listOfNotNull(stars, top.joinToString(" · ").ifEmpty { null }).joinToString("\n"),
        story,
        if (story.isEmpty()) "" else facts.joinToString(" · "),
        names.under("Alternative Names"),
        links.under("Links"),
    ).filter(String::isNotEmpty).joinToString("\n\n")
}

/** The name, marked when the chapter is locked or has music. */
internal fun SChapter.fullName(): String {
    val locked = contentAccess is SChapter.ContentAccess.Locked || contentAccess is SChapter.ContentAccess.Scheduled
    return (if (locked) "🔒 " else "") + orNull(::name).orEmpty() + (if (hasMusic) " ♫" else "")
}

private fun List<String>.under(label: String) =
    if (isEmpty()) "" else joinToString("\n", prefix = "**$label:**\n")

private val INDENT = Regex("""^[ \t]+""", RegexOption.MULTILINE)

// Emphasis, links, tags and code, then what starts a quote, heading, list, fence, rule or table.
private val MARKDOWN = Regex(
    """[\\*_\[\]<]|`(?=[^`]*`)|^(?:>|#{1,6}(?=\s|$)|[-+](?=\s|$)|~{3}|[-=:|~][-=:|~ \t]*$)|(?<=^\d{1,9})[.)](?=\s|$)""",
    RegexOption.MULTILINE,
)

/** Text of a source, which is not meant as Markdown. */
private fun String.escaped() = trim().replace(INDENT, "").replace(MARKDOWN) { "\\${it.value}" }

private fun String.encoded() = replace(" ", "%20").replace("(", "%28").replace(")", "%29").replace("`", "%60")
