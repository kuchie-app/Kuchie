// Copyright (c) 2023 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import '../../../../graphql/__generated__/schema.graphql.dart';
import 'graphql/__generated__/fragment.graphql.dart';

typedef SourcePreference = Fragment$SourcePreference;

typedef CheckBoxPreference = Fragment$SourcePreference$$CheckBoxPreference;

typedef SwitchPreferenceCompat = Fragment$SourcePreference$$SwitchPreference;

typedef ListPreference = Fragment$SourcePreference$$ListPreference;

typedef MultiSelectListPreference
    = Fragment$SourcePreference$$MultiSelectListPreference;

typedef EditTextPreference = Fragment$SourcePreference$$EditTextPreference;

typedef SourcePreferenceChange = Input$SourcePreferenceChangeInput;

extension SourcePreferenceChanged on SourcePreference {
  /// This setting as it will read once [change] is saved.
  SourcePreference changedBy(SourcePreferenceChange change) => switch (this) {
        final CheckBoxPreference setting =>
          setting.copyWith(checkBoxValue: change.checkBoxState),
        final SwitchPreferenceCompat setting =>
          setting.copyWith(switchValue: change.switchState),
        final ListPreference setting =>
          setting.copyWith(listValue: change.listState),
        final MultiSelectListPreference setting =>
          setting.copyWith(multiSelectValue: change.multiSelectState),
        final EditTextPreference setting =>
          setting.copyWith(editTextValue: change.editTextState),
        _ => this,
      };
}
