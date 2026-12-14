import 'dart:ui' show Locale;

part 'local_text_data.dart';

/// [english] in the language of [locale], for text that `localText` writes
/// in English and [indonesian] at the place it shows. Both arrive with their
/// values already filled in, so text with values is found by its shape:
/// "Checking 3 of 10 titles" by "Checking {{a}} of {{b}} titles", confirmed
/// by the Indonesian having its own shape too, so a loose shape such as
/// "{{a}} of {{b}}" doesn't catch other text. Text not known stays English.
String translateLocalText(Locale locale, String english, String indonesian) {
  final texts =
      _translations['${locale.languageCode}_${locale.scriptCode}'] ??
      _translations['${locale.languageCode}_${locale.countryCode}'] ??
      _translations[locale.languageCode];
  if (texts == null) return english;
  final index = _exact[english];
  if (index != null) return texts[index];
  final known = _found[texts];
  final key = '$english\u0000$indonesian';
  final kept = known?[key];
  if (kept != null) return kept;
  final translated = _fill(texts, english, indonesian);
  final cache = known ?? (_found[texts] = {});
  // Bounded: values such as counts and sizes change all the time.
  if (cache.length >= 512) cache.clear();
  return cache[key] = translated;
}

/// [translateLocalText] for a locale named as `AppLocalizations.localeName`
/// names it ("pt_BR", "zh_Hant"), where no BuildContext is at hand.
String localTextIn(String localeName, String english, String indonesian) {
  final [language, ...rest] = localeName.split(RegExp('[_-]'));
  if (language == 'id') return indonesian;
  if (language == 'en') return english;
  final tag = rest.firstOrNull;
  final locale = tag == null
      ? Locale(language)
      : tag.length == 4
      ? Locale.fromSubtags(languageCode: language, scriptCode: tag)
      : Locale(language, tag);
  return translateLocalText(locale, english, indonesian);
}

String _fill(List<String> texts, String english, String indonesian) {
  for (final template in _templates) {
    if (!english.startsWith(template.prefix) ||
        !english.endsWith(template.suffix)) {
      continue;
    }
    final match = template.pattern.firstMatch(english);
    if (match == null || !template.indonesian.hasMatch(indonesian)) continue;
    final values = <String, String>{};
    for (var i = 0; i < template.names.length; i++) {
      values.putIfAbsent(template.names[i], () => match.group(i + 1)!);
    }
    return texts[template.index].replaceAllMapped(
      _placeholder,
      (found) => values[found.group(1)] ?? found.group(0)!,
    );
  }
  return english;
}

final _placeholder = RegExp(r'\{\{(.*?)\}\}');

/// Text without values, by its English.
final Map<String, int> _exact = {
  for (var i = 0; i < _sources.length; i++)
    if (!_sources[i].contains('{{')) _sources[i]: i,
};

/// Text with values; those with the most fixed text first, so a shape as
/// loose as "{{a}} of {{b}}" is only tried after the more exact ones.
final List<_Template> _templates = () {
  final templates = <_Template>[];
  for (var i = 0; i < _sources.length; i++) {
    final source = _sources[i];
    final matches = _placeholder.allMatches(source).toList();
    if (matches.isEmpty) continue;
    final names = <String>[];
    final pattern = _shape(source, names);
    final tail = source.substring(matches.last.end);
    templates.add(
      _Template(
        index: i,
        prefix: source.substring(0, matches.first.start),
        suffix: tail,
        pattern: pattern,
        indonesian: _shape(_indonesian[i], []),
        names: names,
        fixed: source.replaceAll(_placeholder, '').length,
      ),
    );
  }
  return templates..sort((a, b) => b.fixed.compareTo(a.fixed));
}();

/// [text] as a pattern: each {{...}} any value, named in [names].
RegExp _shape(String text, List<String> names) {
  final pattern = StringBuffer('^');
  var last = 0;
  for (final match in _placeholder.allMatches(text)) {
    pattern
      ..write(RegExp.escape(text.substring(last, match.start)))
      ..write('(.*?)');
    names.add(match.group(1)!);
    last = match.end;
  }
  pattern
    ..write(RegExp.escape(text.substring(last)))
    ..write(r'$');
  return RegExp(pattern.toString(), dotAll: true);
}

/// Text with values translated lately, per language.
final _found = Expando<Map<String, String>>();

final class _Template {
  const _Template({
    required this.index,
    required this.prefix,
    required this.suffix,
    required this.pattern,
    required this.indonesian,
    required this.names,
    required this.fixed,
  });

  final int index;
  final String prefix;
  final String suffix;
  final RegExp pattern;
  final RegExp indonesian;
  final List<String> names;
  final int fixed;
}

/// For tests: the English texts, the Indonesian of those with values, and
/// their translations per language.
({
  List<String> sources,
  List<String> indonesian,
  Map<String, List<String>> translations,
})
get localTextTableForTest =>
    (sources: _sources, indonesian: _indonesian, translations: _translations);
