package app.kuchie.locale;

import java.text.DateFormatSymbols;
import java.text.spi.DateFormatSymbolsProvider;
import java.util.Calendar;
import java.util.Locale;

/** Names for SimpleDateFormat; see KuchieDateNames. */
public final class KuchieDateFormatSymbolsProvider extends DateFormatSymbolsProvider {
  @Override
  public DateFormatSymbols getInstance(Locale locale) {
    // The root symbols (English) fill anything the table leaves out.
    var symbols = DateFormatSymbols.getInstance(Locale.ROOT);
    symbols = (DateFormatSymbols) symbols.clone();
    String[] months = KuchieDateNames.array(Calendar.MONTH, Calendar.LONG_FORMAT, locale, KuchieDateNames.MONTHS, 0);
    if (months != null) symbols.setMonths(months);
    String[] shortMonths = KuchieDateNames.array(Calendar.MONTH, Calendar.SHORT_FORMAT, locale, KuchieDateNames.MONTHS, 0);
    if (shortMonths != null) symbols.setShortMonths(shortMonths);
    String[] weekdays = KuchieDateNames.array(Calendar.DAY_OF_WEEK, Calendar.LONG_FORMAT, locale, 8, 1);
    if (weekdays != null) symbols.setWeekdays(weekdays);
    String[] shortWeekdays = KuchieDateNames.array(Calendar.DAY_OF_WEEK, Calendar.SHORT_FORMAT, locale, 8, 1);
    if (shortWeekdays != null) symbols.setShortWeekdays(shortWeekdays);
    String[] amPm = KuchieDateNames.array(Calendar.AM_PM, Calendar.SHORT_FORMAT, locale, 2, 0);
    if (amPm != null && !amPm[0].isEmpty() && !amPm[1].isEmpty()) symbols.setAmPmStrings(amPm);
    String[] eras = KuchieDateNames.array(Calendar.ERA, Calendar.SHORT_FORMAT, locale, 2, 0);
    if (eras != null && !eras[0].isEmpty() && !eras[1].isEmpty()) symbols.setEras(eras);
    return symbols;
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
