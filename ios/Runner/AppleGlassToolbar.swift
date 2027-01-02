// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import Flutter
import UIKit

final class AppleGlassToolbarFactory: NSObject, FlutterPlatformViewFactory {
  private static let viewType = "kuchie/apple_liquid_glass/toolbar"
  private let messenger: FlutterBinaryMessenger

  private init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let messenger = registrar.messenger()
    let channel = FlutterMethodChannel(name: viewType, binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "isSupported" else {
        result(FlutterMethodNotImplemented)
        return
      }
      if #available(iOS 26.0, *) {
        result(true)
      } else {
        result(false)
      }
    }
    if #available(iOS 26.0, *) {
      registrar.register(AppleGlassToolbarFactory(messenger: messenger), withId: viewType)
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
    if #available(iOS 26.0, *) {
      return AppleGlassToolbar(
        frame: frame,
        channel: FlutterMethodChannel(
          name: "\(Self.viewType)/\(viewId)", binaryMessenger: messenger
        ),
        configuration: args as? [String: Any] ?? [:]
      )
    }
    preconditionFailure("AppleGlassToolbar requires iOS 26")
  }
}

@available(iOS 26.0, *)
private final class AppleGlassToolbar: NSObject, FlutterPlatformView {
  private let container: UIView
  private let surface = UIVisualEffectView()
  private let chrome = UIView()
  private let stack = UIStackView()
  private let channel: FlutterMethodChannel
  private var actionIDs: [String] = []
  private var widths: [NSLayoutConstraint] = []
  private var lyingDown: [NSLayoutConstraint] = []
  private var standing: [NSLayoutConstraint] = []
  private var menuDefinitions: [String: NSArray] = [:]
  private var symbols: [String: String] = [:]
  private var holds: [String: UILongPressGestureRecognizer] = [:]
  private let divider = UIView()

  init(frame: CGRect, channel: FlutterMethodChannel, configuration: [String: Any]) {
    container = UIView(frame: frame)
    self.channel = channel
    super.init()

    container.isOpaque = false
    // The buttons are 44 points high: larger text leaves room for two letters.
    container.maximumContentSizeCategory = .extraExtraLarge
    surface.cornerConfiguration = .capsule()
    surface.translatesAutoresizingMaskIntoConstraints = false
    container.addSubview(surface)
    chrome.translatesAutoresizingMaskIntoConstraints = false
    stack.alignment = .center
    stack.spacing = 4
    stack.translatesAutoresizingMaskIntoConstraints = false
    chrome.addSubview(stack)
    NSLayoutConstraint.activate([
      surface.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 2),
      surface.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -2),
      surface.topAnchor.constraint(equalTo: container.topAnchor, constant: 2),
      surface.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -2),
    ])
    placeChrome(in: container)
    lyingDown = [
      stack.leadingAnchor.constraint(equalTo: chrome.leadingAnchor),
      stack.trailingAnchor.constraint(equalTo: chrome.trailingAnchor),
      stack.centerYAnchor.constraint(equalTo: chrome.centerYAnchor),
    ]
    // One below the other, in the strip beside the page on an iPhone Duo.
    standing = [
      stack.topAnchor.constraint(equalTo: chrome.topAnchor),
      stack.centerXAnchor.constraint(equalTo: chrome.centerXAnchor),
    ]
    NSLayoutConstraint.activate(lyingDown)
    update(configuration)

    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "update" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let configuration = call.arguments as? [String: Any] else {
        result(FlutterError(code: "invalid_configuration", message: nil, details: nil))
        return
      }
      self?.update(configuration)
      result(nil)
    }
  }

  deinit {
    channel.setMethodCallHandler(nil)
  }

  func view() -> UIView { container }

  /// Joined buttons sit inside their glass, which moves with the finger only for touches in it.
  /// Buttons with glass of their own stay beside it.
  private func placeChrome(in host: UIView) {
    guard chrome.superview !== host else { return }
    chrome.removeFromSuperview()
    host.addSubview(chrome)
    NSLayoutConstraint.activate([
      chrome.leadingAnchor.constraint(equalTo: surface.leadingAnchor),
      chrome.trailingAnchor.constraint(equalTo: surface.trailingAnchor),
      chrome.topAnchor.constraint(equalTo: surface.topAnchor),
      chrome.bottomAnchor.constraint(equalTo: surface.bottomAnchor),
    ])
  }

  private func update(_ configuration: [String: Any]) {
    guard let actions = configuration["actions"] as? [[String: Any]] else { return }
    let ids = actions.compactMap { $0["id"] as? String }
    guard actions.count == ids.count else { return }
    let joined = configuration["joined"] as? Bool == true && actions.count > 1
    placeChrome(in: joined ? surface.contentView : container)
    if joined && surface.effect == nil {
      let shade = UIColor.kuchieARGB(configuration["shade"])
      let glass = UIGlassEffect(style: shade == nil ? .regular : .clear)
      glass.tintColor = shade
      glass.isInteractive = true
      surface.effect = glass
    } else if !joined && surface.effect != nil {
      surface.effect = nil
    }

    container.overrideUserInterfaceStyle =
      configuration["dark"] as? Bool == true ? .dark : .light
    stack.semanticContentAttribute =
      configuration["rtl"] as? Bool == true ? .forceRightToLeft : .forceLeftToRight

    let upright = configuration["upright"] as? Bool == true
    if upright != (stack.axis == .vertical) {
      NSLayoutConstraint.deactivate(upright ? lyingDown : standing)
      stack.axis = upright ? .vertical : .horizontal
      NSLayoutConstraint.activate(upright ? standing : lyingDown)
    }

    let quiet = configuration["quiet"] as? Bool == true

    // Clear glass dimmed by this colour. Regular glass would turn light or dark with what
    // lies behind it, each button on its own.
    let shade = UIColor.kuchieARGB(configuration["shade"])

    if ids != actionIDs {
      for view in stack.arrangedSubviews { view.removeFromSuperview() }
      widths = []
      menuDefinitions = [:]
      holds = [:]
      for id in ids {
        let button = UIButton(
          configuration: joined ? .plain() : .glass(),
          primaryAction: UIAction { [weak self] _ in
            self?.channel.invokeMethod("press", arguments: id)
          }
        )
        button.accessibilityIdentifier = "kuchie.toolbar.\(id)"
        stack.addArrangedSubview(button)
        let width = button.widthAnchor.constraint(equalToConstant: 44)
        // A Flutter transition can resize the host one frame before its configuration arrives.
        width.priority = .defaultHigh
        widths.append(width)
        NSLayoutConstraint.activate([
          width,
          button.heightAnchor.constraint(equalToConstant: 44),
        ])
      }
      actionIDs = ids
      divider.removeFromSuperview()
      if quiet && !upright { placeDivider(rtl: configuration["rtl"] as? Bool == true) }
    }

    for (index, pair) in zip(stack.arrangedSubviews, actions).enumerated() {
      let (view, action) = pair
      guard let button = view as? UIButton, let symbol = action["symbol"] as? String else {
        continue
      }
      let width = (action["width"] as? NSNumber)?.doubleValue ?? 48
      widths[index].constant = width - 4
      var style: UIButton.Configuration =
        joined ? .plain() : shade == nil ? .glass() : .prominentClearGlass()
      if let shade {
        style.baseBackgroundColor = shade
        style.baseForegroundColor = .white
      }
      style.cornerStyle = .capsule
      style.image = symbol.isEmpty ? nil : Self.image(symbol)
      let title = action["title"] as? String
      let symbolLeads = action["symbolLeading"] as? Bool == true
      let titleLeads = action["alignTitleLeading"] as? Bool == true
      style.preferredSymbolConfigurationForImage =
        quiet
        ? UIImage.SymbolConfiguration(
          pointSize: title == nil ? 16 : 14, weight: title == nil ? .regular : .medium)
        : UIImage.SymbolConfiguration(
          pointSize: title == nil || symbolLeads ? Self.pointSize(symbol) : 12,
          weight: .semibold
        )
      style.contentInsets = .zero
      if let title {
        style.title = title
        style.titleLineBreakMode = .byTruncatingTail
        style.imagePlacement = .trailing
        style.imagePadding = quiet ? 7 : 8
        style.contentInsets = NSDirectionalEdgeInsets(
          top: 0, leading: quiet ? 15 : 12, bottom: 0, trailing: 12)
        if symbolLeads || symbol.isEmpty {
          // Digits of one width: a count that changes does not move its neighbours.
          var text = AttributedString(title)
          text.font =
            quiet
            ? UIFont.monospacedDigitSystemFont(ofSize: 15, weight: .medium)
            : UIFont.monospacedDigitSystemFont(ofSize: 17, weight: .semibold)
          // The count stays as clear as the page; only the symbols step back.
          if quiet && action["color"] == nil { text.foregroundColor = UIColor.label }
          style.attributedTitle = text
        }
        if symbolLeads {
          style.imagePlacement = .leading
          if titleLeads { style.contentInsets.trailing = 0 }
        }
      }
      if joined {
        style.baseForegroundColor =
          shade != nil ? .white : quiet ? .label.withAlphaComponent(0.78) : .label
        style.baseBackgroundColor = nil
      }
      // Flutter sends an opaque colour as a 64-bit number, which `as? UInt32` refuses.
      if let color = UIColor.kuchieARGB(action["color"]) {
        style.baseForegroundColor = color
        // Glass draws a template image in its own colour.
        style.image = style.image?.withTintColor(color, renderingMode: .alwaysOriginal)
      }
      let enabled = action["enabled"] as? Bool == true
      // UIKit greys out a disabled button's glass; a shaded one keeps its colour and dims its icon.
      let keepsColour = shade != nil && !joined
      if keepsColour && !enabled {
        style.baseForegroundColor = .white.withAlphaComponent(0.35)
      }
      if button.configuration != style { button.configuration = style }
      if let before = symbols.updateValue(symbol, forKey: ids[index]), before != symbol,
        action["pops"] as? Bool == true
      {
        Self.pop(button)
      }
      button.contentHorizontalAlignment = titleLeads ? .leading : .center
      button.isEnabled = enabled || keepsColour
      if keepsColour {
        button.isUserInteractionEnabled = enabled
        button.accessibilityTraits = enabled ? .button : [.button, .notEnabled]
      }
      button.accessibilityLabel = action["label"] as? String
      button.accessibilityValue = action["accessibilityValue"] as? String
      let id = ids[index]
      setHold(action["hold"] as? String, of: button, id: id)
      if let menu = action["menu"] as? [[String: Any]], !menu.isEmpty {
        let definition = menu as NSArray
        if menuDefinitions[id] != definition {
          button.menu = UIMenu(children: menu.compactMap { menuElement($0, actionID: id) })
          button.showsMenuAsPrimaryAction = true
          menuDefinitions[id] = definition
        }
      } else if menuDefinitions.removeValue(forKey: id) != nil {
        button.showsMenuAsPrimaryAction = false
        button.menu = nil
      }
    }
  }

  /// Holding the button down does something else than a tap, which then doesn't count.
  private func setHold(_ label: String?, of button: UIButton, id: String) {
    button.accessibilityCustomActions = label.map { label in
      [
        UIAccessibilityCustomAction(name: label) { [weak self] _ in
          self?.channel.invokeMethod("hold", arguments: id)
          return true
        }
      ]
    }
    if label == nil {
      if let hold = holds.removeValue(forKey: id) { button.removeGestureRecognizer(hold) }
    } else if holds[id] == nil {
      let hold = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
      hold.name = id
      button.addGestureRecognizer(hold)
      holds[id] = hold
    }
  }

  @objc private func held(_ hold: UILongPressGestureRecognizer) {
    guard hold.state == .began, let id = hold.name else { return }
    channel.invokeMethod("hold", arguments: id)
  }

  /// A thin line between the first button and those after it.
  private func placeDivider(rtl: Bool) {
    guard stack.arrangedSubviews.count > 1, let first = stack.arrangedSubviews.first else { return }
    divider.backgroundColor = .label.withAlphaComponent(0.16)
    divider.isUserInteractionEnabled = false
    divider.translatesAutoresizingMaskIntoConstraints = false
    chrome.addSubview(divider)
    NSLayoutConstraint.activate([
      divider.centerXAnchor.constraint(
        equalTo: rtl ? first.leftAnchor : first.rightAnchor, constant: rtl ? -2 : 2),
      divider.centerYAnchor.constraint(equalTo: chrome.centerYAnchor),
      divider.widthAnchor.constraint(equalToConstant: 1),
      divider.heightAnchor.constraint(equalToConstant: 20),
    ])
  }

  /// The new symbol springs up, as the heart of a series does.
  private static func pop(_ button: UIButton) {
    button.layoutIfNeeded()
    let spring = CASpringAnimation(perceptualDuration: 0.3, bounce: 0.4)
    spring.keyPath = "transform.scale"
    spring.fromValue = 0.6
    spring.toValue = 1
    button.imageView?.layer.add(spring, forKey: "pop")
  }

  private static var pointSizes: [String: CGFloat] = [:]

  /// 18 points, less for a symbol so wide that it would touch the edge of the glass.
  private static func pointSize(_ symbol: String) -> CGFloat {
    if let size = pointSizes[symbol] { return size }
    let width =
      image(symbol)?.applyingSymbolConfiguration(
        UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold)
      )?.size.width ?? 0
    let size = width > 30 ? 18 * 30 / width : 18
    pointSizes[symbol] = size
    return size
  }

  private static var combinedImages: [String: UIImage] = [:]

  /// "cloud+checkmark" is a cloud with a small checkmark in it.
  private static func image(_ symbol: String) -> UIImage? {
    let names = symbol.split(separator: "+").map(String.init)
    guard names.count == 2 else { return AppleSymbols.image(symbol) }
    if let image = combinedImages[symbol] { return image }
    guard
      let outer = UIImage(
        systemName: names[0],
        withConfiguration: UIImage.SymbolConfiguration(pointSize: 19, weight: .medium)
      ),
      let inner = UIImage(
        systemName: names[1],
        withConfiguration: UIImage.SymbolConfiguration(pointSize: 7, weight: .heavy)
      )
    else { return nil }
    let image = UIGraphicsImageRenderer(size: outer.size).image { _ in
      outer.draw(at: .zero)
      inner.draw(
        at: CGPoint(
          x: (outer.size.width - inner.size.width) / 2,
          y: outer.size.height * 0.56 - inner.size.height / 2
        )
      )
    }.withRenderingMode(.alwaysTemplate)
    combinedImages[symbol] = image
    return image
  }

  private func menuElement(_ item: [String: Any], actionID: String) -> UIMenuElement? {
    guard let id = item["id"] as? String, let title = item["title"] as? String else {
      return nil
    }
    let image = (item["symbol"] as? String).flatMap(AppleSymbols.image)
    let destructive = item["destructive"] as? Bool == true
    if let definitions = item["children"] as? [[String: Any]], !definitions.isEmpty {
      var options: UIMenu.Options = destructive ? .destructive : []
      if item["inline"] as? Bool == true { options.insert(.displayInline) }
      return UIMenu(
        title: title,
        image: image,
        options: options,
        children: definitions.compactMap { menuElement($0, actionID: actionID) }
      )
    }
    var attributes: UIMenuElement.Attributes = destructive ? .destructive : []
    if item["enabled"] as? Bool != true { attributes.insert(.disabled) }
    return UIAction(
      title: title,
      subtitle: item["subtitle"] as? String,
      image: image,
      attributes: attributes,
      state: item["selected"] as? Bool == true ? .on : .off
    ) { [weak self] _ in
      self?.channel.invokeMethod("menuSelect", arguments: ["action": actionID, "item": id])
    }
  }
}
