// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../constants/db_keys.dart';
import '../../../constants/enum.dart';
import '../../../utils/extensions/custom_extensions.dart';
import '../../../utils/mixin/shared_preferences_client_mixin.dart';
import '../../../utils/motion/reduce_motion.dart';
import '../../settings/presentation/reader/widgets/reader_paged_prefs/reader_paged_prefs.dart';
import '../domain/book_look.dart';

class BookFontSize extends Notifier<int?>
    with SharedPreferenceClientMixin<int> {
  @override
  int? build() => initialize(DBKeys.bookFontSize);
}

final bookFontSizeProvider = NotifierProvider<BookFontSize, int?>(
  BookFontSize.new,
);

class BookFontKey extends Notifier<BookFont?>
    with SharedPreferenceEnumClientMixin<BookFont> {
  @override
  BookFont? build() => initialize(DBKeys.bookFont, enumList: BookFont.values);
}

final bookFontProvider = NotifierProvider<BookFontKey, BookFont?>(
  BookFontKey.new,
);

class BookSpacingKey extends Notifier<BookSpacing?>
    with SharedPreferenceEnumClientMixin<BookSpacing> {
  @override
  BookSpacing? build() =>
      initialize(DBKeys.bookSpacing, enumList: BookSpacing.values);
}

final bookSpacingProvider = NotifierProvider<BookSpacingKey, BookSpacing?>(
  BookSpacingKey.new,
);

class BookPaperKey extends Notifier<BookPaper?>
    with SharedPreferenceEnumClientMixin<BookPaper> {
  @override
  BookPaper? build() =>
      initialize(DBKeys.bookPaper, enumList: BookPaper.values);
}

final bookPaperProvider = NotifierProvider<BookPaperKey, BookPaper?>(
  BookPaperKey.new,
);

class BookScroll extends Notifier<bool?>
    with SharedPreferenceClientMixin<bool> {
  @override
  bool? build() => initialize(DBKeys.bookScroll);
}

final bookScrollProvider = NotifierProvider<BookScroll, bool?>(BookScroll.new);

/// How books look, on the app's own brightness until a paper is picked.
BookLook watchBookLook(BuildContext context, WidgetRef ref) {
  final theme = context.theme;
  final own = theme.brightness == Brightness.light
      ? BookPaper.white
      : theme.scaffoldBackgroundColor == BookPaper.black.background
      ? BookPaper.black
      : BookPaper.dark;
  return BookLook(
    fontSize: (ref.watch(bookFontSizeProvider) ?? DBKeys.bookFontSize.initial)
        .clamp(BookLook.minFontSize, BookLook.maxFontSize),
    font: ref.watch(bookFontProvider) ?? DBKeys.bookFont.initial,
    spacing: ref.watch(bookSpacingProvider) ?? DBKeys.bookSpacing.initial,
    paper: ref.watch(bookPaperProvider) ?? own,
    scroll: ref.watch(bookScrollProvider) ?? DBKeys.bookScroll.initial,
    animated:
        ref.watch(animatePageTransitionsProvider).ifNull(true) &&
        !context.reduceMotion,
  );
}
