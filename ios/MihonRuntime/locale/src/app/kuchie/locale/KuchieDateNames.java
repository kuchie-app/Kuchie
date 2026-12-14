package app.kuchie.locale;

import java.io.BufferedReader;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.util.Calendar;
import java.util.HashMap;
import java.util.LinkedHashSet;
import java.util.Locale;
import java.util.Map;
import java.util.Set;

/**
 * Month, weekday, AM/PM and era names for languages beyond English.
 *
 * <p>The iPhone runtime image holds java.base alone, whose locale data is
 * English only: "Juni 3, 2024" or "3 de junio de 2024" did not parse and
 * chapters came without a date. These names come from a full JDK's CLDR
 * data at build time and reach the runtime through the public locale SPI
 * ({@code -Djava.locale.providers=CLDR,SPI}), which does not depend on the
 * runtime's internal classes.
 */
final class KuchieDateNames {
  private KuchieDateNames() {}

  /** tag -> "field/style" -> name -> value. */
  private static final Map<String, Map<String, Map<String, Integer>>> NAMES = load();

  private static Map<String, Map<String, Map<String, Integer>>> load() {
    var names = new HashMap<String, Map<String, Map<String, Integer>>>();
    try (InputStream in = KuchieDateNames.class.getResourceAsStream("date-names.tsv")) {
      if (in == null) return names;
      var reader = new BufferedReader(new InputStreamReader(in, StandardCharsets.UTF_8));
      for (String line; (line = reader.readLine()) != null; ) {
        String[] parts = line.split("\t");
        if (parts.length < 4) continue;
        var map = new HashMap<String, Integer>();
        for (int i = 3; i < parts.length; i++) {
          int eq = parts[i].lastIndexOf('=');
          if (eq > 0) map.put(parts[i].substring(0, eq), Integer.parseInt(parts[i].substring(eq + 1)));
        }
        names.computeIfAbsent(parts[0], key -> new HashMap<>()).put(parts[1] + "/" + parts[2], map);
      }
    } catch (IOException | RuntimeException ignored) {
      // Without the table the runtime keeps its English names.
    }
    return names;
  }

  /** The table for [locale]: its language and script, else its language. */
  private static Map<String, Map<String, Integer>> table(Locale locale) {
    if (locale == null || locale.getLanguage().isEmpty()) return null;
    if (!locale.getScript().isEmpty()) {
      var scripted = NAMES.get(locale.getLanguage() + "-" + locale.getScript());
      if (scripted != null) return scripted;
    }
    return NAMES.get(locale.getLanguage());
  }

  static Locale[] locales() {
    Set<Locale> locales = new LinkedHashSet<>();
    for (String tag : NAMES.keySet()) {
      Locale locale = Locale.forLanguageTag(tag);
      locales.add(locale);
    }
    return locales.toArray(new Locale[0]);
  }

  static boolean supports(Locale locale) {
    return table(locale) != null;
  }

  static Map<String, Integer> names(int field, int style, Locale locale) {
    var table = table(locale);
    if (table == null) return null;
    var names = table.get(field + "/" + style);
    if (names == null && (style & 0x8000) != 0) {
      // No stand-alone forms: the format forms serve.
      names = table.get(field + "/" + (style & ~0x8000));
    }
    return names;
  }

  /** The name for [value], preferring the longest of equal choices. */
  static String name(int field, int value, int style, Locale locale) {
    var names = names(field, style, locale);
    if (names == null) return null;
    String best = null;
    for (var entry : names.entrySet()) {
      if (entry.getValue() == value && (best == null || entry.getKey().length() > best.length())) {
        best = entry.getKey();
      }
    }
    return best;
  }

  static String[] array(int field, int style, Locale locale, int size, int first) {
    var names = names(field, style, locale);
    if (names == null) return null;
    var out = new String[size];
    java.util.Arrays.fill(out, "");
    for (int value = first; value < size; value++) {
      String name = name(field, value, style, locale);
      if (name != null) out[value] = name;
    }
    return out;
  }

  static final int MONTHS = Calendar.DECEMBER + 2; // 12 months and UNDECIMBER
}
