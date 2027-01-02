// Copyright (c) 2022 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:material_ui/material_ui.dart';

import '../../../../utils/extensions/custom_extensions.dart';
import '../../../../widgets/emoticons.dart';
import '../../../../widgets/kuchie_character_motion.dart';

/// Sources, Extensions and Migrate share one search, so each says the same at
/// the same height when it finds nothing.
class BrowseNoSearchResults extends StatelessWidget {
  const BrowseNoSearchResults({super.key, this.button});

  final Widget? button;

  @override
  Widget build(BuildContext context) => Emoticons(
    illustration: KuchieCharacterPhase.noResults,
    title: context.l10n.noSearchResults,
    subTitle: context.l10n.tryDifferentSearchTerm,
    button: button,
  );
}
