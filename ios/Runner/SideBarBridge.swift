// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import Flutter
import UIKit

/// Tells lib/src/widgets/ios/side_bar.dart where iOS leaves room for buttons in the strip beside
/// the page on an iPhone Duo. Any other device has no such strip and is never told of one.
final class SideBarBridge: NSObject {
  private static var shared: SideBarBridge?

  private let channel: FlutterMethodChannel

  private init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(name: "kuchie/side_bar", binaryMessenger: messenger)
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "room" else {
        result(FlutterMethodNotImplemented)
        return
      }
      result(self?.room())
    }
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    shared = SideBarBridge(messenger: registrar.messenger())
  }

  #if compiler(>=6.4)
    private var probe: UIView?

    private func room() -> [String: Any]? {
      guard #available(iOS 27.1, *), UIDevice.current.userInterfaceIdiom == .phone else {
        return nil
      }
      if let probe = probe as? SideBarProbe { return probe.room }
      let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      guard let window = scenes.flatMap(\.windows).first(where: { $0.rootViewController != nil })
      else { return nil }
      let probe = SideBarProbe(frame: window.bounds)
      probe.onChange = { [weak self] room in
        self?.channel.invokeMethod("room", arguments: room)
      }
      // Below the app's own view: it measures and shows nothing.
      window.insertSubview(probe, at: 0)
      self.probe = probe
      return probe.room
    }
  #else
    private func room() -> [String: Any]? { nil }
  #endif
}

#if compiler(>=6.4)
  /// Follows the room of a bar in the strip, as large as the window.
  @available(iOS 27.1, *)
  private final class SideBarProbe: UIView {
    var onChange: (([String: Any]) -> Void)?

    private let bar = UIView()
    private var edge = UIVerticalBarEdge.unspecified
    private var followed: [NSLayoutConstraint] = []
    private var told: NSDictionary?

    override init(frame: CGRect) {
      super.init(frame: frame)
      isUserInteractionEnabled = false
      isAccessibilityElement = false
      accessibilityElementsHidden = true
      autoresizingMask = [.flexibleWidth, .flexibleHeight]
      bar.isHidden = true
      bar.translatesAutoresizingMaskIntoConstraints = false
      addSubview(bar)
      registerForTraitChanges(UITraitCollection.systemTraitsAffectingVerticalBarEdge) {
        (probe: SideBarProbe, _: UITraitCollection) in
        probe.setNeedsLayout()
      }
    }

    required init?(coder: NSCoder) {
      fatalError("init(coder:) has not been implemented")
    }

    /// Nil without a strip, and while the clock is hidden: the buttons stay where they were.
    var room: [String: Any]? {
      guard edge != .unspecified, !bar.frame.isEmpty,
        window?.windowScene?.statusBarManager?.isStatusBarHidden == false
      else { return nil }
      return [
        "width": Double(bounds.width.rounded()),
        "height": Double(bounds.height.rounded()),
        "left": bar.frame.midX < bounds.midX,
        "top": Double(bar.frame.minY),
        "bottom": Double(bounds.height - bar.frame.maxY),
      ]
    }

    override func layoutSubviews() {
      follow(traitCollection.verticalBarEdge)
      super.layoutSubviews()
      // Once the fold or turn has settled.
      DispatchQueue.main.async { [weak self] in
        guard let self, let room = self.room else { return }
        let telling = room as NSDictionary
        guard self.told != telling else { return }
        self.told = telling
        self.onChange?(room)
      }
    }

    private func follow(_ next: UIVerticalBarEdge) {
      guard next != edge else { return }
      edge = next
      NSLayoutConstraint.deactivate(followed)
      let side: NSDirectionalRectEdge
      switch next {
      case .leading: side = .leading
      case .trailing: side = .trailing
      default:
        followed = []
        return
      }
      let guide = layoutGuide(for: .bar(onEdge: side, extent: 48))
      followed = [
        bar.topAnchor.constraint(equalTo: guide.topAnchor),
        bar.bottomAnchor.constraint(equalTo: guide.bottomAnchor),
        bar.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
        bar.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
      ]
      NSLayoutConstraint.activate(followed)
    }
  }
#endif
