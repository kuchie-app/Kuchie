// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/services.dart';

/// The system's icons on Kuchie's glass buttons and in their menus.
///
/// Each takes a moment to load the first time it is shown, and a page with a
/// menu shows a dozen at once, just as it slides in. One missing here still
/// shows, only later; a test finds those.
const appleSymbols = [
  'ellipsis',
  'chevron.backward',
  'magnifyingglass',
  'line.3.horizontal.decrease',
  'line.3.horizontal.decrease.circle.fill',
  'xmark',
  'checkmark',
  'checklist',
  'checklist.unchecked',
  'eye',
  'eye.slash',
  'tag',
  'bookmark',
  'bookmark.fill',
  'arrow.down.circle',
  'arrow.down.circle.dotted',
  'icloud.and.arrow.down',
  'heart',
  'trash',
  'pencil',
  'checkmark.circle',
  'circle',
  'folder',
  'folder.badge.plus',
  'square.and.pencil',
  'arrow.left.arrow.right',
  'square.stack',
  'square.stack.3d.up',
  'arrow.clockwise',
  'arrow.counterclockwise',
  'globe',
  'server.rack',
  'lightbulb',
  '10.circle',
  'arrow.down',
  'arrow.down.to.line',
  'arrow.up.to.line',
  'arrow.up.and.down.text.horizontal',
  'arrow.left.and.right.square',
  'arrow.uturn.backward',
  'books.vertical',
  'calendar',
  'clock',
  'eyeglasses',
  'exclamationmark.circle',
  'xmark.circle',
  'pin',
  'plus',
  'puzzlepiece.extension',
  'questionmark.circle',
  'shuffle',
  'square.and.arrow.down',
  'square.and.arrow.up',
  'square.grid.2x2',
  'square.grid.3x3',
  'square.on.square',
  'list.bullet',
  'list.number',
  'chevron.down',
  'chevron.up',
  'chevron.left',
  'chevron.right',
  'chevron.forward',
  'gearshape',
  'translate',
  'wand.and.stars',
  'play.circle',
  'pause.circle',
  'hand.tap',
  'crop',
  'book',
  'doc',
  'rectangle.expand.vertical',
  'rotate.right',
  'circle.lefthalf.filled',
  'textformat.size',
];

/// Loads [appleSymbols] beside the work of the screen, so that no page waits
/// for them as it opens.
Future<void> warmAppleSymbols() async {
  try {
    await const MethodChannel(
      'kuchie/apple_liquid_glass',
    ).invokeMethod<void>('warmSymbols', appleSymbols);
  } on PlatformException {
    // They load when they are shown.
  } on MissingPluginException {
    // An engine without the app's own channels.
  }
}
