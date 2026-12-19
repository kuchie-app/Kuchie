// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../widgets/server_image.dart';

/// A tracker's icon: Kuchie's trackers ship theirs ("asset:" paths), a
/// server's come over the network.
class TrackerIcon extends StatelessWidget {
  const TrackerIcon(this.icon, {super.key, required this.size});

  final String icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (icon.startsWith('asset:')) {
      return Image.asset(
        icon.substring('asset:'.length),
        width: size,
        height: size,
        cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round(),
        errorBuilder: (_, _, _) =>
            Icon(FluentIcons.arrow_sync_24_regular, size: size),
      );
    }
    return ServerImage(
      imageUrl: icon,
      size: Size.square(size),
      progressIndicatorBuilder: (_, _, _) =>
          Icon(FluentIcons.arrow_sync_24_regular, size: size),
    );
  }
}
