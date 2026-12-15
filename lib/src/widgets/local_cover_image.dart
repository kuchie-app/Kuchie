// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:material_ui/material_ui.dart';

/// A cover kept on this device, decoded no larger than [size] shows it.
class LocalCoverImage extends StatelessWidget {
  const LocalCoverImage({super.key, required this.image, required this.size});

  final ImageProvider image;
  final Size size;

  @override
  Widget build(BuildContext context) => Image(
    image: ResizeImage.resizeIfNeeded(
      (size.width * MediaQuery.devicePixelRatioOf(context)).round(),
      null,
      image,
    ),
    width: size.width,
    height: size.height,
    fit: BoxFit.cover,
    errorBuilder: (_, _, _) =>
        SizedBox.fromSize(size: size, child: const Icon(Icons.book_outlined)),
  );
}
