// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import Flutter
import UIKit

extension UIColor {
  /// Decodes a Flutter `Color.toARGB32()` value; nil keeps the system tint.
  static func kuchieARGB(_ value: Any?) -> UIColor? {
    guard let number = value as? NSNumber else { return nil }
    let argb = number.uint32Value
    return UIColor(
      red: CGFloat((argb >> 16) & 255) / 255,
      green: CGFloat((argb >> 8) & 255) / 255,
      blue: CGFloat(argb & 255) / 255,
      alpha: CGFloat((argb >> 24) & 255) / 255
    )
  }
}

/// The system's icons, each looked up once.
enum AppleSymbols {
  private static var images: [String: UIImage] = [:]

  static func image(_ name: String) -> UIImage? {
    if let image = images[name] { return image }
    let image = UIImage(systemName: name)
    images[name] = image
    return image
  }

  /// [name] as a tab bar draws it, for a line [height] points high. Nil when there is no such icon.
  static func png(_ name: String, height: Double, scale: Double) -> Data? {
    let size = UIImage.SymbolConfiguration(
      pointSize: height * 0.75, weight: .medium, scale: .large)
    guard
      let symbol = image(name)?.applyingSymbolConfiguration(size)?
        .withTintColor(.black, renderingMode: .alwaysOriginal)
    else { return nil }
    let format = UIGraphicsImageRendererFormat()
    format.scale = scale
    return UIGraphicsImageRenderer(size: symbol.size, format: format).pngData { _ in
      symbol.draw(at: .zero)
    }
  }

  /// Loads [names] and draws them in the sizes of glass buttons, away from the main thread: an
  /// icon seen for the first time holds the screen for a moment, and pages show many at once.
  static func warm(_ names: [String]) {
    DispatchQueue.global(qos: .utility).async {
      let sizes = [
        UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold),
        UIImage.SymbolConfiguration(pointSize: 16, weight: .regular),
      ]
      var loaded: [String: UIImage] = [:]
      for name in names {
        autoreleasepool {
          guard let image = UIImage(systemName: name) else { return }
          for size in sizes { _ = image.applyingSymbolConfiguration(size)?.cgImage }
          loaded[name] = image
        }
      }
      // The digits of a selection's count, which have a font of their own.
      var count = AttributedString("0")
      count.font = UIFont.monospacedDigitSystemFont(ofSize: 15, weight: .medium)
      _ = NSAttributedString(count).size()
      // The page numbers beside the reader's slider.
      _ = NumberFormatter().string(from: 0)
      DispatchQueue.main.async { images.merge(loaded) { known, _ in known } }
    }
  }
}

final class AppleLiquidGlassTabBarFactory: NSObject, FlutterPlatformViewFactory {
  private static let channelName = "kuchie/apple_liquid_glass"
  private static let viewType = channelName + "/tab_bar"
  private let messenger: FlutterBinaryMessenger

  private init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let messenger = registrar.messenger()
    let channel = FlutterMethodChannel(name: channelName, binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "isSupported":
        if #available(iOS 26.0, *) {
          result(true)
        } else {
          result(false)
        }
      case "physicalMemory":
        // Dart decides whether the glass effects suit this device.
        result(NSNumber(value: ProcessInfo.processInfo.physicalMemory))
      case "warmSymbols":
        AppleSymbols.warm(call.arguments as? [String] ?? [])
        result(nil)
      case "symbolImage":
        // A tab's icon for Flutter to draw.
        guard
          let arguments = call.arguments as? [String: Any],
          let name = arguments["name"] as? String,
          let size = arguments["size"] as? Double,
          let scale = arguments["scale"] as? Double,
          let png = AppleSymbols.png(name, height: size, scale: scale)
        else {
          result(nil)
          return
        }
        result(FlutterStandardTypedData(bytes: png))
      case "followTheme":
        // A light iPhone opened the system's own menus light for a moment
        // over a dark Kuchie.
        let style: UIUserInterfaceStyle = switch call.arguments as? String {
        case "dark": .dark
        case "light": .light
        default: .unspecified
        }
        for scene in UIApplication.shared.connectedScenes {
          (scene as? UIWindowScene)?.windows.forEach { $0.overrideUserInterfaceStyle = style }
        }
        result(nil)
      case "lowPowerMode":
        // Animations go light while the battery saver is on.
        result(ProcessInfo.processInfo.isLowPowerModeEnabled)
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    if #available(iOS 26.0, *) {
      // The Dart side always claims these touches, so waiting on Flutter's
      // gesture arena only cancels quick taps whenever the UI thread is busy
      // (launch, building a heavy tab), leaving the tab unselected.
      registrar.register(
        AppleLiquidGlassTabBarFactory(messenger: messenger),
        withId: viewType,
        gestureRecognizersBlockingPolicy:
          FlutterPlatformViewGestureRecognizersBlockingPolicyDoNotBlockGesture
      )
    }
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    AppleLiquidGlassTabBar(
      frame: frame,
      channel: FlutterMethodChannel(
        name: "\(Self.viewType)/\(viewId)", binaryMessenger: messenger
      ),
      arguments: args
    )
  }
}

private final class AppleLiquidGlassTabBar: NSObject, FlutterPlatformView, UITabBarDelegate {
  private let container: TabBarContainer
  private let channel: FlutterMethodChannel
  private var symbols: [String] = []

  init(frame: CGRect, channel: FlutterMethodChannel, arguments: Any?) {
    container = TabBarContainer(frame: frame)
    self.channel = channel
    super.init()
    container.tabBar.delegate = self
    container.onBarHeight = { [weak channel] height in
      channel?.invokeMethod("barHeight", arguments: Double(height))
    }
    if let configuration = arguments as? [String: Any] {
      update(configuration)
    }
    channel.setMethodCallHandler { [weak self] call, result in
      if call.method == "small" {
        self?.container.setSmall(call.arguments as? Bool == true)
        result(nil)
        return
      }
      guard call.method == "update" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let configuration = call.arguments as? [String: Any] else {
        result(FlutterError(
          code: "invalid_configuration", message: "Expected a tab bar configuration", details: nil
        ))
        return
      }
      self?.update(configuration)
      result(nil)
    }
  }

  deinit {
    channel.setMethodCallHandler(nil)
  }

  func view() -> UIView {
    container
  }

  func tabBar(_ tabBar: UITabBar, didSelect item: UITabBarItem) {
    channel.invokeMethod("select", arguments: item.tag)
  }

  private func update(_ configuration: [String: Any]) {
    guard let tabs = configuration["tabs"] as? [[String: Any]],
      let selectedIndex = configuration["selectedIndex"] as? Int,
      tabs.indices.contains(selectedIndex)
    else { return }

    let tabBar = container.tabBar
    tabBar.overrideUserInterfaceStyle = configuration["dark"] as? Bool == true ? .dark : .light
    // The selected tab follows the app theme's accent instead of system blue.
    tabBar.tintColor = UIColor.kuchieARGB(configuration["tint"])
    tabBar.semanticContentAttribute =
      configuration["rtl"] as? Bool == true ? .forceRightToLeft : .forceLeftToRight

    let nextSymbols = tabs.map { $0["symbol"] as? String ?? "" }
    if symbols != nextSymbols {
      symbols = nextSymbols
      tabBar.setItems(
        tabs.indices.map { index in
          UITabBarItem(
            title: tabs[index]["title"] as? String,
            image: AppleSymbols.image(nextSymbols[index]),
            tag: index
          )
        },
        animated: false
      )
    }
    guard let items = tabBar.items else { return }
    for (item, tab) in zip(items, tabs) {
      let title = tab["title"] as? String
      let badge = tab["badge"] as? String
      if item.title != title { item.title = title }
      if item.badgeValue != badge { item.badgeValue = badge }
    }
    guard tabBar.selectedItem !== items[selectedIndex] else { return }
    if configuration["reduceMotion"] as? Bool == true {
      UIView.performWithoutAnimation {
        tabBar.selectedItem = items[selectedIndex]
        tabBar.layoutIfNeeded()
      }
    } else {
      tabBar.selectedItem = items[selectedIndex]
    }
  }
}

private final class TabBarContainer: UIView {
  let tabBar = UITabBar(frame: .zero)

  /// Flutter reserves more room than the bar takes; touches above the bar go
  /// to the page below.
  var onBarHeight: ((CGFloat) -> Void)?
  private var reportedHeight: CGFloat = 0

  override init(frame: CGRect) {
    super.init(frame: frame)
    isOpaque = false
    addSubview(tabBar)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    // Anchor the first measurement at the bottom so UIKit sees the window inset.
    if tabBar.frame.isEmpty {
      tabBar.frame = bounds
    }
    let fittedHeight = tabBar.sizeThatFits(
      CGSize(width: bounds.width, height: .greatestFiniteMagnitude)
    ).height
    let height = fittedHeight > 0 ? min(fittedHeight, bounds.height) : bounds.height
    // Not its frame: that has no meaning while the bar is drawn small.
    tabBar.bounds = CGRect(x: 0, y: 0, width: bounds.width, height: height)
    tabBar.center = CGPoint(x: bounds.midX, y: bounds.height - height / 2)
    if height > 0, height != reportedHeight {
      reportedHeight = height
      onBarHeight?(height)
    }
  }

  /// Small while a list scrolls on, with every tab still there to tap. The
  /// system animates it, so Flutter draws nothing for it.
  func setSmall(_ small: Bool) {
    guard #available(iOS 26.0, *) else { return }
    UIView.animate(
      springDuration: 0.34, bounce: 0.12,
      options: [.beginFromCurrentState, .allowUserInteraction]
    ) {
      self.tabBar.transform = small ? CGAffineTransform(scaleX: 0.84, y: 0.84) : .identity
    }
  }

  override func safeAreaInsetsDidChange() {
    super.safeAreaInsetsDidChange()
    setNeedsLayout()
  }
}
