package app.kuchie.locale;

import java.util.Locale;
import java.util.Map;
import java.util.spi.CalendarNameProvider;

/** Calendar field names for java.time and Calendar; see KuchieDateNames. */
public final class KuchieCalendarNameProvider extends CalendarNameProvider {
  @Override
  public String getDisplayName(String calendarType, int field, int value, int style, Locale locale) {
    if (!"gregory".equals(calendarType)) return null;
    return KuchieDateNames.name(field, value, style, locale);
  }

  @Override
  public Map<String, Integer> getDisplayNames(String calendarType, int field, int style, Locale locale) {
    if (!"gregory".equals(calendarType)) return null;
    return KuchieDateNames.names(field, style, locale);
  }

  @Override
  public Locale[] getAvailableLocales() {
    return KuchieDateNames.locales();
  }

  @Override
  public boolean isSupportedLocale(Locale locale) {
    return KuchieDateNames.supports(locale);
  }
}
