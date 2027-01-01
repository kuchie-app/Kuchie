// Copyright (c) 2027 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:kuchie/src/l10n/generated/app_localizations.dart';
import 'package:kuchie/src/utils/theme/brand.dart';
import 'package:kuchie/src/widgets/manga_cover/grid/manga_cover_grid_tile.dart';
import 'package:kuchie/src/widgets/manga_cover/widgets/continue_reading_button.dart';
import 'package:material_ui/material_ui.dart';

/// The title over a cover was a dense ListTile. It is lighter now and must
/// stand where it stood.
void main() {
  final cover = MemoryImage(
    base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAAECAAAAABqswrmAAAADElEQVR4nGNoYABDAAgIAgGxLR1jAAAAAElFTkSuQmCC',
    ),
  );

  Widget at(double width, double scale, Widget child) => ProviderScope(
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: MediaQuery(
        data: MediaQueryData(textScaler: TextScaler.linear(scale)),
        child: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: width, height: 300, child: child),
          ),
        ),
      ),
    ),
  );

  testWidgets('the cover title stands where a dense ListTile put it', (
    tester,
  ) async {
    for (final width in [90.0, 120.0, 180.0, 260.0]) {
      for (final scale in [1.0, 1.6]) {
        for (final title in ['One', 'A title that needs more than a line']) {
          for (final button in [false, true]) {
            final size = overlayTitleFontSize(width);
            await tester.pumpWidget(
              at(
                width,
                scale,
                Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Material(
                      child: ListTile(
                        contentPadding: const EdgeInsets.fromLTRB(9, 0, 8, 0),
                        dense: true,
                        title: Text(
                          title,
                          overflow: TextOverflow.ellipsis,
                          maxLines: 2,
                          style: TextStyle(
                            color: OnImage.text,
                            fontSize: size,
                            letterSpacing: size == kOverlayTitleFontSize
                                ? kOverlayTitleTracking
                                : 0,
                            height: 1.3,
                            shadows: const [
                              Shadow(color: OnImage.shadow, blurRadius: 3),
                            ],
                          ),
                        ),
                        trailing: button
                            ? ContinueReadingButton(
                                onPressed: () {},
                                size: 28,
                                iconSize: 16,
                              )
                            : null,
                      ),
                    ),
                  ],
                ),
              ),
            );
            List<Object?> measures() => [
              tester.getRect(find.text(title)),
              tester
                  .widget<RichText>(
                    find.descendant(
                      of: find.text(title),
                      matching: find.byType(RichText),
                    ),
                  )
                  .text
                  .style,
              if (button) tester.getRect(find.byType(ContinueReadingButton)),
            ];
            final before = measures();
            await tester.pumpWidget(
              at(
                width,
                scale,
                MangaCoverGridTile(
                  coverImage: cover,
                  titleOverride: title,
                  showBadges: false,
                  cardMargin: EdgeInsets.zero,
                  onPressed: () {},
                  onContinueReading: button ? () {} : null,
                ),
              ),
            );
            expect(
              measures(),
              before,
              reason: '$width wide, text x$scale, "$title", button $button',
            );
          }
        }
      }
    }
  });
}
