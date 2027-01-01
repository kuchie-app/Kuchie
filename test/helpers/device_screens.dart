// Copyright (c) 2027 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'dart:ui';

/// The screens Kuchie runs on, in points, from the smallest iPhone to the
/// largest iPad, upright and on their side.
const deviceScreens = <String, Size>{
  'iPhone SE 1': Size(320, 568),
  'iPhone 6s, 7, 8, SE 2, SE 3': Size(375, 667),
  'iPhone 8 Plus': Size(414, 736),
  'iPhone X, XS, 11 Pro, 13 mini': Size(375, 812),
  'iPhone XR, 11': Size(414, 896),
  'iPhone 17 Pro Max': Size(440, 956),
  'iPad 5 to 9': Size(810, 1080),
  'iPad mini 5': Size(768, 1024),
  'iPad Pro 13': Size(1032, 1376),
  'iPhone SE 1 on its side': Size(568, 320),
  'iPhone 8 on its side': Size(667, 375),
  'iPhone XR on its side': Size(896, 414),
  'iPad on its side': Size(1080, 810),
};

/// The largest text iOS offers, past what most layouts are drawn for.
const largestText = 3.1;
