// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:material_ui/material_ui.dart';

/// Rows inside an iOS settings group: plain text rows with iOS switches, as
/// on iOS Settings' inner pages. Only a row with a coloured tile has an icon.
class IOSSettingsGroupScope extends InheritedWidget {
  const IOSSettingsGroupScope({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<IOSSettingsGroupScope>() !=
      null;

  @override
  bool updateShouldNotify(IOSSettingsGroupScope oldWidget) => false;
}

/// A settings row's plain icon, left out inside an iOS settings group.
Widget? settingsLeading(BuildContext context, Widget? icon) =>
    IOSSettingsGroupScope.of(context) ? null : icon;
