// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import Flutter
import UIKit

final class AppleGlassSegmentsFactory: NSObject, FlutterPlatformViewFactory {
  private static let channelName = "kuchie/apple_glass_segments"
  private static let viewType = channelName + "/control"
  private let messenger: FlutterBinaryMessenger

  private init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    let messenger = registrar.messenger()
    let channel = FlutterMethodChannel(name: channelName, binaryMessenger: messenger)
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
      registrar.register(AppleGlassSegmentsFactory(messenger: messenger), withId: viewType)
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
    let configuration = args as? [String: Any] ?? [:]
    let channel = FlutterMethodChannel(
      name: "\(Self.viewType)/\(viewId)", binaryMessenger: messenger
    )
    if #available(iOS 26.0, *) {
      return AppleGlassSegmentTrack(frame: frame, channel: channel, configuration: configuration)
    }
    preconditionFailure("AppleGlassSegmentTrack requires iOS 26")
  }
}

@available(iOS 26.0, *)
private final class AppleGlassSegmentTrack: NSObject, FlutterPlatformView {
  private let container: SlidingContainer
  private let glass: UIGlassEffect
  private let surface: UIVisualEffectView
  private let segments: SegmentScrollView
  private let channel: FlutterMethodChannel

  init(frame: CGRect, channel: FlutterMethodChannel, configuration: [String: Any]) {
    glass = UIGlassEffect(style: .regular)
    glass.isInteractive = true
    surface = UIVisualEffectView(effect: glass)
    container = SlidingContainer(frame: frame, content: surface)
    segments = SegmentScrollView(
      scrollable: configuration["scrollable"] as? Bool == true,
      upright: configuration["upright"] as? Bool == true)
    self.channel = channel
    super.init()

    surface.cornerConfiguration = .capsule()
    segments.translatesAutoresizingMaskIntoConstraints = false
    surface.contentView.addSubview(segments)
    NSLayoutConstraint.activate([
      segments.leadingAnchor.constraint(equalTo: surface.contentView.leadingAnchor),
      segments.trailingAnchor.constraint(equalTo: surface.contentView.trailingAnchor),
      segments.topAnchor.constraint(equalTo: surface.contentView.topAnchor),
      segments.bottomAnchor.constraint(equalTo: surface.contentView.bottomAnchor),
    ])
    segments.onSelect = { [weak self] index in
      self?.channel.invokeMethod("select", arguments: index)
    }
    update(configuration)
    channel.setMethodCallHandler { [weak self] call, result in
      if call.method == "position" {
        // The pages are being swiped: the selection follows the finger.
        if let position = call.arguments as? Double {
          self?.segments.follow(position: CGFloat(position))
        }
        result(nil)
        return
      }
      if call.method == "away" {
        self?.slide(away: call.arguments as? Bool == true)
        result(nil)
        return
      }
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

  /// Out of the way while a list scrolls on, and back. The system animates it, so Flutter draws
  /// nothing for it; away, there is no glass left to draw either.
  private func slide(away: Bool) {
    UIView.animate(
      springDuration: 0.34, bounce: 0,
      options: [.beginFromCurrentState, .allowUserInteraction]
    ) {
      self.surface.effect = away ? nil : self.glass
      self.segments.alpha = away ? 0 : 1
      self.surface.transform = away ? CGAffineTransform(translationX: 0, y: -16) : .identity
    }
  }

  private func update(_ configuration: [String: Any]) {
    guard let labels = configuration["labels"] as? [String],
      let selectedIndex = configuration["selectedIndex"] as? Int,
      labels.indices.contains(selectedIndex)
    else { return }
    surface.overrideUserInterfaceStyle = configuration["dark"] as? Bool == true ? .dark : .light
    segments.update(
      labels: labels,
      symbols: configuration["symbols"] as? [String] ?? [],
      counts: (configuration["counts"] as? [Int] ?? []).map { $0 < 0 ? nil : $0 },
      alertCounts: configuration["alertCounts"] as? Bool == true,
      dark: configuration["dark"] as? Bool == true,
      actionIndices: Set(configuration["actionIndices"] as? [Int] ?? []),
      selectedIndex: selectedIndex,
      selectedColor: UIColor.kuchieARGB(configuration["selectedColor"]),
      rtl: configuration["rtl"] as? Bool == true,
      reduceMotion: configuration["reduceMotion"] as? Bool == true
    )
  }
}

/// Holds [content] at its own size, wherever its transform moves it.
private final class SlidingContainer: UIView {
  private let content: UIView

  init(frame: CGRect, content: UIView) {
    self.content = content
    super.init(frame: frame)
    isOpaque = false
    addSubview(content)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    // Not its frame: that has no meaning while it is moved.
    content.bounds = CGRect(origin: .zero, size: bounds.size)
    content.center = CGPoint(x: bounds.midX, y: bounds.midY)
  }
}

private final class SegmentScrollView: UIScrollView {
  private let scrollable: Bool
  /// The symbols alone, one below the other, for the strip beside the page on an iPhone Duo.
  private let upright: Bool
  private let selection = UIView()
  private let font = UIFont.systemFont(ofSize: 15, weight: .semibold)
  private var buttons: [UIButton] = []
  private var labels: [String] = []
  private var symbols: [String] = []
  private var counts: [Int?] = []
  private var alertCounts = false
  private var dark = false
  private var actionIndices = Set<Int>()
  private var rtl = false
  private var reduceMotion = false
  private var selectedIndex: Int?
  private var selectedColor: UIColor?
  private var viewportSize = CGSize.zero
  private var needsSegmentLayout = true
  private var revealAfterLayout = false
  var onSelect: ((Int) -> Void)?

  init(scrollable: Bool, upright: Bool) {
    self.scrollable = scrollable
    self.upright = upright
    super.init(frame: .zero)
    isScrollEnabled = scrollable
    showsHorizontalScrollIndicator = false
    showsVerticalScrollIndicator = false
    contentInsetAdjustmentBehavior = .never
    semanticContentAttribute = .forceLeftToRight
    delaysContentTouches = false
    clipsToBounds = true
    layer.cornerCurve = .continuous
    selection.backgroundColor = UIColor { traits in
      if traits.userInterfaceStyle == .dark {
        return UIColor.white.withAlphaComponent(
          traits.accessibilityContrast == .high ? 0.34 : 0.15
        )
      }
      return UIColor.black.withAlphaComponent(
        traits.accessibilityContrast == .high ? 0.25 : 0.09
      )
    }
    selection.isUserInteractionEnabled = false
    selection.isAccessibilityElement = false
    selection.layer.cornerCurve = .continuous
    addSubview(selection)
  }

  required init?(coder: NSCoder) {
    fatalError("init(coder:) has not been implemented")
  }

  override func touchesShouldCancel(in view: UIView) -> Bool {
    true
  }

  func update(
    labels: [String], symbols: [String], counts: [Int?], alertCounts: Bool, dark: Bool,
    actionIndices: Set<Int>, selectedIndex: Int, selectedColor: UIColor?, rtl: Bool,
    reduceMotion: Bool
  ) {
    self.selectedColor = selectedColor
    self.reduceMotion = reduceMotion
    self.actionIndices = actionIndices
    if self.labels != labels || self.symbols != symbols || self.counts != counts
      || self.alertCounts != alertCounts || self.dark != dark
    {
      self.labels = labels
      self.symbols = symbols
      self.counts = counts
      self.alertCounts = alertCounts
      self.dark = dark
      if buttons.count != labels.count {
        buttons.forEach { $0.removeFromSuperview() }
        buttons = labels.indices.map { index in
          let button = UIButton(type: .system)
          button.titleLabel?.font = font
          button.titleLabel?.lineBreakMode = .byTruncatingTail
          button.setTitleColor(.label, for: .normal)
          button.setTitleColor(.secondaryLabel, for: .highlighted)
          button.tag = index
          button.addTarget(self, action: #selector(tapped(_:)), for: .touchUpInside)
          addSubview(button)
          return button
        }
        accessibilityElements = buttons
        self.selectedIndex = nil
      }
      let symbolConfiguration = UIImage.SymbolConfiguration(
        pointSize: upright ? 18 : 14, weight: .semibold)
      for (index, button) in buttons.enumerated() {
        let icon = symbols.indices.contains(index) && !symbols[index].isEmpty
          ? UIImage(systemName: symbols[index], withConfiguration: symbolConfiguration) : nil
        var style = UIButton.Configuration.plain()
        style.image = icon
        style.imagePlacement = .leading
        style.imagePadding = 5
        style.titleLineBreakMode = .byTruncatingTail
        style.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 8, bottom: 0, trailing: 8)
        style.baseForegroundColor = .label
        var title = AttributedString(labels[index])
        title.font = font
        let count = counts.indices.contains(index) ? counts[index] : nil
        if upright {
          style.contentInsets = .zero
          button.configuration = style
          button.accessibilityLabel = count.map { "\(labels[index]), \($0)" } ?? labels[index]
          badge(button, count: count)
          continue
        }
        if let count {
          // The count sits in its own small pill beside the name.
          var gap = AttributedString("  ")
          gap.font = UIFont.systemFont(ofSize: 6)
          title += gap
          title += AttributedString(NSAttributedString(attachment: countPill(count)))
        }
        style.attributedTitle = title
        button.configuration = style
        button.accessibilityLabel = count.map { "\(labels[index]), \($0)" } ?? labels[index]
      }
      needsSegmentLayout = true
    }
    if self.rtl != rtl {
      self.rtl = rtl
      needsSegmentLayout = true
      revealAfterLayout = true
    }
    select(selectedIndex)
    colorLabels()
    if needsSegmentLayout { setNeedsLayout() }
  }

  /// The count over the symbol's upper corner, as a tab bar shows it.
  private func badge(_ button: UIButton, count: Int?) {
    let tag = 1000
    button.viewWithTag(tag)?.removeFromSuperview()
    guard let count, let image = countPill(count).image else { return }
    let badge = UIImageView(image: image)
    badge.tag = tag
    badge.isUserInteractionEnabled = false
    badge.translatesAutoresizingMaskIntoConstraints = false
    button.addSubview(badge)
    NSLayoutConstraint.activate([
      badge.centerXAnchor.constraint(equalTo: button.centerXAnchor, constant: 11),
      badge.centerYAnchor.constraint(equalTo: button.centerYAnchor, constant: -11),
    ])
  }

  /// A badge holding [count], drawn once per label change: white on red as
  /// iOS marks notifications when [alertCounts], else a quiet grey pill.
  private func countPill(_ count: Int) -> NSTextAttachment {
    let height: CGFloat = alertCounts ? 18 : 22
    let text = NSAttributedString(
      string: alertCounts && count > 99 ? "99+" : "\(count)",
      attributes: [
        .font: UIFont.monospacedDigitSystemFont(ofSize: alertCounts ? 12 : 13, weight: .semibold),
        .foregroundColor: alertCounts ? UIColor.white : (dark ? UIColor.white : UIColor.black),
      ]
    )
    let textSize = text.size()
    let size = CGSize(
      width: max(height, ceil(textSize.width) + (alertCounts ? 10 : 14)), height: height)
    let image = UIGraphicsImageRenderer(size: size).image { _ in
      (alertCounts
        ? UIColor.systemRed
        : dark ? UIColor.white.withAlphaComponent(0.16) : UIColor.black.withAlphaComponent(0.08))
        .setFill()
      UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: height / 2).fill()
      text.draw(at: CGPoint(
        x: (size.width - textSize.width) / 2, y: (size.height - textSize.height) / 2))
    }
    let attachment = NSTextAttachment(image: image)
    // Centred on the name's cap height.
    attachment.bounds = CGRect(
      x: 0, y: (font.capHeight - height) / 2, width: size.width, height: height)
    return attachment
  }

  private func colorLabels() {
    for (index, button) in buttons.enumerated() {
      let color = index == selectedIndex ? selectedColor ?? .label : .label
      if button.configuration?.baseForegroundColor != color {
        button.configuration?.baseForegroundColor = color
      }
    }
  }

  @objc private func tapped(_ button: UIButton) {
    if !actionIndices.contains(button.tag) {
      select(button.tag)
      colorLabels()
    }
    onSelect?(button.tag)
  }

  private func select(_ index: Int) {
    guard selectedIndex != index else { return }
    let animate = selectedIndex != nil && !reduceMotion
    selectedIndex = index
    for (buttonIndex, button) in buttons.enumerated() {
      if buttonIndex == index {
        button.accessibilityTraits.insert(.selected)
      } else {
        button.accessibilityTraits.remove(.selected)
      }
    }
    if needsSegmentLayout || viewportSize != bounds.size || bounds.isEmpty {
      revealAfterLayout = true
      setNeedsLayout()
    } else {
      showSelection(animated: animate, reveal: true)
    }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    guard !bounds.isEmpty, !buttons.isEmpty,
      needsSegmentLayout || viewportSize != bounds.size
    else { return }
    needsSegmentLayout = false
    let resized = viewportSize != bounds.size
    viewportSize = bounds.size
    layer.cornerRadius = min(bounds.width, bounds.height) / 2

    if upright {
      let height = bounds.height / CGFloat(buttons.count)
      for (index, button) in buttons.enumerated() {
        button.frame = CGRect(
          x: 0, y: height * CGFloat(index), width: bounds.width, height: height)
      }
      contentSize = bounds.size
      showSelection(animated: false, reveal: false)
      revealAfterLayout = false
      return
    }

    let natural = buttons.map { max(64, ceil($0.intrinsicContentSize.width) + 12) }
    let equal = bounds.width / CGFloat(buttons.count)
    let values: [CGFloat]
    if scrollable {
      values = natural
    } else if natural.allSatisfy({ $0 <= equal }) {
      values = Array(repeating: equal, count: buttons.count)
    } else {
      // A label with its count wider than an equal share (Extensions and its
      // updates): each gets its own width and the rest is shared, instead of
      // every label cut to a third. Squeezed only when even that won't fit.
      let total = natural.reduce(0, +)
      values = total <= bounds.width
        ? natural
        : natural.map { $0 * bounds.width / total }
    }
    let measuredWidth = values.reduce(0, +)
    let extraWidth = max(0, bounds.width - measuredWidth) / CGFloat(values.count)
    let trackWidth = max(measuredWidth, bounds.width)
    var offset: CGFloat = 0
    for (index, width) in values.enumerated() {
      let segmentWidth = width + extraWidth
      let x = rtl ? trackWidth - offset - segmentWidth : offset
      buttons[index].frame = CGRect(x: x, y: 0, width: segmentWidth, height: bounds.height)
      offset += segmentWidth
    }
    if contentSize.width != trackWidth || contentSize.height != bounds.height {
      contentSize = CGSize(width: trackWidth, height: bounds.height)
    }
    showSelection(animated: false, reveal: revealAfterLayout || resized)
    revealAfterLayout = false
  }

  /// Places the selection part way between two segments while the pages are
  /// swiped; 1.4 is 40% of the way from the second segment to the third.
  func follow(position: CGFloat) {
    guard !buttons.isEmpty, !needsSegmentLayout, !bounds.isEmpty else { return }
    let clamped = min(max(position, 0), CGFloat(buttons.count - 1))
    let lower = Int(clamped.rounded(.down))
    let upper = min(lower + 1, buttons.count - 1)
    let fraction = clamped - CGFloat(lower)
    let from = buttons[lower].frame
    let to = buttons[upper].frame
    let segment = CGRect(
      x: from.minX + (to.minX - from.minX) * fraction,
      y: from.minY,
      width: from.width + (to.width - from.width) * fraction,
      height: from.height
    )
    let thumb = segment.insetBy(dx: 4, dy: 4)
    // Drop a running tap animation; the swipe position is the truth now.
    selection.layer.removeAllAnimations()
    selection.layer.cornerRadius = max(0, thumb.height / 2)
    selection.frame = thumb
    guard scrollable else { return }
    if segment.width > bounds.width {
      let x = rtl ? segment.maxX - bounds.width : segment.minX
      setContentOffset(CGPoint(x: x, y: 0), animated: false)
    } else {
      scrollRectToVisible(segment, animated: false)
    }
  }

  private func showSelection(animated: Bool, reveal: Bool) {
    guard let selectedIndex, buttons.indices.contains(selectedIndex) else { return }
    let segment = buttons[selectedIndex].frame
    let thumb = segment.insetBy(dx: 4, dy: 4)
    selection.layer.cornerRadius = max(
      0, (upright ? min(thumb.width, thumb.height) : thumb.height) / 2)
    if animated {
      UIView.animate(
        withDuration: 0.25,
        delay: 0,
        options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseInOut]
      ) { self.selection.frame = thumb }
    } else {
      selection.frame = thumb
    }
    guard scrollable, reveal else { return }
    if segment.width > bounds.width {
      let x = rtl ? segment.maxX - bounds.width : segment.minX
      setContentOffset(CGPoint(x: x, y: 0), animated: animated)
    } else {
      scrollRectToVisible(segment, animated: animated)
    }
  }
}
