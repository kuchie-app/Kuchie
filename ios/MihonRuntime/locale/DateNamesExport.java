import java.io.*;
import java.nio.charset.StandardCharsets;
import java.util.*;

/**
 * Writes the month, weekday, AM/PM and era names of every locale this JDK
 * knows (run on a full JDK at build time) for {@code KuchieDateNames}.
 *
 * <p>Line format: {@code tag \t field \t style \t name=value \t ...}.
 */
public final class DateNamesExport {
  private static final int[] FIELDS = {Calendar.MONTH, Calendar.DAY_OF_WEEK, Calendar.AM_PM, Calendar.ERA};
  private static final int[] STYLES = {
    Calendar.LONG_FORMAT, Calendar.SHORT_FORMAT, Calendar.NARROW_FORMAT,
    Calendar.LONG_STANDALONE, Calendar.SHORT_STANDALONE, Calendar.NARROW_STANDALONE,
  };

  public static void main(String[] args) throws IOException {
    var locales = new TreeMap<String, Locale>();
    for (Locale locale : Calendar.getAvailableLocales()) {
      if (locale.getLanguage().isEmpty() || locale.getLanguage().equals("en")) continue;
      // Language and script only: regional spellings rarely differ for
      // dates, and a per-region table would multiply the size.
      Locale base = new Locale.Builder().setLanguage(locale.getLanguage()).setScript(locale.getScript()).build();
      locales.putIfAbsent(base.toLanguageTag(), base);
    }
    try (var out = new PrintWriter(new OutputStreamWriter(new FileOutputStream(args[0]), StandardCharsets.UTF_8))) {
      for (var entry : locales.entrySet()) {
        var calendar = new GregorianCalendar(entry.getValue());
        for (int field : FIELDS) {
          for (int style : STYLES) {
            Map<String, Integer> names = calendar.getDisplayNames(field, style, entry.getValue());
            if (names == null || names.isEmpty()) continue;
            var line = new StringBuilder(entry.getKey()).append('\t').append(field).append('\t').append(style);
            for (var name : new TreeMap<>(names).entrySet()) {
              String key = name.getKey();
              if (key.indexOf('\t') >= 0 || key.indexOf('\n') >= 0 || key.indexOf('=') >= 0) continue;
              line.append('\t').append(key).append('=').append(name.getValue());
            }
            out.println(line);
          }
        }
      }
    }
  }
}
