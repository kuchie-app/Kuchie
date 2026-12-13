// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at http://mozilla.org/MPL/2.0/.

import Flutter
import UIKit

@available(iOS 26.0, *)
final class AppleGlassSheetFactory: NSObject, FlutterPlatformViewFactory {
  static func register(with registrar: FlutterPluginRegistrar) {
    registrar.register(AppleGlassSheetFactory(), withId: "kuchie/apple_liquid_glass/sheet")
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(
    withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?
  ) -> FlutterPlatformView {
    let configuration = args as? [String: Any]
    return AppleGlassSheet(
      frame: frame, dark: configuration?["dark"] as? Bool == true,
      capsule: configuration?["capsule"] as? Bool == true,
      shade: UIColor.kuchieARGB(configuration?["shade"]),
      materialize: configuration?["materialize"] as? Bool == true)
  }
}

@available(iOS 26.0, *)
private final class AppleGlassSheet: NSObject, FlutterPlatformView {
  private let surface = UIVisualEffectView(effect: UIGlassEffect(style: .regular))

  init(frame: CGRect, dark: Bool, capsule: Bool, shade: UIColor?, materialize: Bool) {
    super.init()
    if let shade {
      let glass = UIGlassEffect(style: .clear)
      glass.tintColor = shade
      surface.effect = glass
    }
    if materialize {
      // Setting the glass inside an animation plays iOS's own materialize
      // effect, as a Liquid Glass menu does when it opens.
      let glass = surface.effect
      surface.effect = nil
      DispatchQueue.main.async { [surface] in
        UIView.animate(withDuration: 0.35) { surface.effect = glass }
      }
    }
    surface.frame = frame
    surface.cornerConfiguration =
      capsule ? .capsule() : .uniformCorners(radius: .fixed(32))
    surface.overrideUserInterfaceStyle = dark ? .dark : .light
    surface.isUserInteractionEnabled = false
    surface.accessibilityElementsHidden = true
  }

  func view() -> UIView { surface }
}
