// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../utils/platform/platform_runtime.dart';

/// Comic Neue (SIL OFL 1.1) letters clean translations and Permanent Marker
/// (Apache 2.0) brushed titles; MI-GAN (MIT) is the
/// model that redraws the art behind erased text, downloaded when the
/// feature is turned on. ONNX Runtime (MIT) runs it on Android.
void registerCleanTranslationLicenses() =>
    LicenseRegistry.addLicense(() async* {
      yield LicenseEntryWithLineBreaks([
        'Comic Neue',
      ], await rootBundle.loadString('assets/licenses/comic-neue-OFL.txt'));
      yield LicenseEntryWithLineBreaks(
        ['Permanent Marker'],
        await rootBundle.loadString(
          'assets/licenses/permanent-marker-Apache-2.0.txt',
        ),
      );
      yield LicenseEntryWithLineBreaks([
        'MI-GAN',
      ], await rootBundle.loadString('assets/licenses/mi-gan-MIT.txt'));
      if (isAndroidRuntime) {
        yield LicenseEntryWithLineBreaks([
          'ONNX Runtime',
        ], await rootBundle.loadString('assets/licenses/onnx-runtime-MIT.txt'));
      }
    });
