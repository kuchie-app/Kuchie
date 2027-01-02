// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at http://mozilla.org/MPL/2.0/.

import Flutter
import UIKit

@available(iOS 26.0, *)
final class AppleGlassReaderSliderFactory: NSObject, FlutterPlatformViewFactory {
  private static let viewType = "kuchie/apple_liquid_glass/reader_slider"
  private let messenger: FlutterBinaryMessenger

  private init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    registrar.register(AppleGlassReaderSliderFactory(messenger: registrar.messenger()),
                       withId: viewType)
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(
    withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?
  ) -> FlutterPlatformView {
    AppleGlassReaderSlider(
      frame: frame,
      channel: FlutterMethodChannel(name: "\(Self.viewType)/\(viewId)", binaryMessenger: messenger),
      configuration: args as? [String: Any] ?? [:]
    )
  }
}

@available(iOS 26.0, *)
private final class AppleGlassReaderSlider: NSObject, FlutterPlatformView, UIGestureRecognizerDelegate {
  private let host = SliderHost()
  private let surface: UIVisualEffectView
  private let slider = PageSlider()
  private let marks = BookmarkMarks()
  private let first = UILabel()
  private let last = UILabel()
  private let channel: FlutterMethodChannel
  private let numbers = NumberFormatter()
  private let numberFont = UIFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
  private var numberWidths: [NSLayoutConstraint] = []
  private var localeTag: String?
  private var pageLabelTemplate: String?
  private var totalText = ""
  private var count = 0
  private var reversed = false
  private let percent: Bool
  private var committedIndex = 0
  private var shownIndex = 0
  private var awaitingIndex: Int?
  private var dragTrack: (start: CGFloat, end: CGFloat, grab: CGFloat)?
  private var isPanning = false

  init(frame: CGRect, channel: FlutterMethodChannel, configuration: [String: Any]) {
    surface = UIVisualEffectView(effect: UIGlassEffect(style: .regular))
    self.channel = channel
    percent = configuration["percent"] as? Bool == true
    super.init()

    host.frame = frame
    host.surface = surface
    host.vertical = configuration["vertical"] as? Bool == true
    host.addSubview(surface)
    surface.cornerConfiguration = .capsule()
    surface.overrideUserInterfaceStyle = .dark
    numbers.numberStyle = .none
    let labels = [first, last]
    for label in labels {
      label.font = numberFont
      label.textColor = .label
      label.adjustsFontSizeToFitWidth = true
      label.minimumScaleFactor = 0.6
      label.isAccessibilityElement = false
      label.setContentHuggingPriority(.required, for: .horizontal)
      label.setContentCompressionResistancePriority(.defaultHigh, for: .horizontal)
      let width = label.widthAnchor.constraint(equalToConstant: 0)
      width.priority = UILayoutPriority(751)
      width.isActive = true
      numberWidths.append(width)
    }
    first.textAlignment = .right
    last.textAlignment = .left
    if host.vertical {
      // The capsule turns a quarter clockwise; keep its page numbers upright.
      for label in labels {
        label.transform = CGAffineTransform(rotationAngle: -.pi / 2)
        label.textAlignment = .center
      }
    }
    if let shade = UIColor.kuchieARGB(configuration["shade"]) {
      let glass = UIGlassEffect(style: .clear)
      glass.tintColor = shade
      surface.effect = glass
      for label in labels { label.textColor = .white }
    }
    slider.sliderStyle = .default
    slider.minimumValue = 0
    slider.isContinuous = true
    slider.accessibilityIdentifier = "kuchie.reader.page-slider"
    slider.setContentHuggingPriority(.defaultLow, for: .horizontal)
    slider.addTarget(self, action: #selector(valueChanged), for: .valueChanged)
    slider.onFinishTracking = { [weak self] in
      guard let self, !self.isPanning else { return }
      self.finishTracking()
    }
    slider.onCancelTracking = { [weak self] in
      guard let self, !self.isPanning else { return }
      self.cancelTracking()
    }
    let tap = UITapGestureRecognizer(target: self, action: #selector(seekToTap(_:)))
    tap.cancelsTouchesInView = false
    slider.addGestureRecognizer(tap)
    let pan = PageSliderPan(target: self, action: #selector(dragThumb(_:)))
    pan.maximumNumberOfTouches = 1
    pan.delegate = self
    slider.addGestureRecognizer(pan)
    tap.require(toFail: pan)

    let row = UIStackView(arrangedSubviews: [first, slider, last])
    row.semanticContentAttribute = .forceLeftToRight
    row.alignment = .center
    row.spacing = 8
    row.translatesAutoresizingMaskIntoConstraints = false
    surface.contentView.addSubview(row)
    NSLayoutConstraint.activate([
      row.leadingAnchor.constraint(equalTo: surface.contentView.leadingAnchor, constant: 12),
      row.trailingAnchor.constraint(equalTo: surface.contentView.trailingAnchor, constant: -12),
      row.centerYAnchor.constraint(equalTo: surface.contentView.centerYAnchor),
      slider.heightAnchor.constraint(equalTo: surface.contentView.heightAnchor),
    ])
    marks.translatesAutoresizingMaskIntoConstraints = false
    marks.turned = host.vertical
    marks.place = { [weak self] page in self?.thumbRect(at: page) }
    surface.contentView.addSubview(marks)
    NSLayoutConstraint.activate([
      marks.leadingAnchor.constraint(equalTo: slider.leadingAnchor),
      marks.trailingAnchor.constraint(equalTo: slider.trailingAnchor),
      marks.topAnchor.constraint(equalTo: slider.topAnchor),
      marks.bottomAnchor.constraint(equalTo: slider.bottomAnchor),
    ])
    update(configuration)

    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "update" else { result(FlutterMethodNotImplemented); return }
      guard let data = call.arguments as? [String: Any] else {
        result(FlutterError(code: "invalid_configuration", message: nil, details: nil))
        return
      }
      self?.update(data)
      result(nil)
    }
  }

  deinit { channel.setMethodCallHandler(nil) }

  func view() -> UIView { host }

  private func update(_ data: [String: Any]) {
    slider.minimumTrackTintColor =
      UIColor.kuchieARGB(data["tint"]) ?? UIColor(red: 0.69, green: 0.78, blue: 1, alpha: 1)
    guard let index = data["index"] as? Int, let count = data["count"] as? Int,
          (0..<max(count, 0)).contains(index) else { return }
    let reversed = data["reversed"] as? Bool == true
    let countChanged = self.count != count
    let directionChanged = self.reversed != reversed
    let configurationChanged = countChanged || directionChanged
    self.count = count
    self.reversed = reversed
    committedIndex = index
    let locale = data["locale"] as? String
    let localeChanged = localeTag != locale
    if localeChanged, let locale {
      localeTag = locale
      numbers.locale = Locale(identifier: locale)
    }
    if countChanged || localeChanged {
      totalText = label(count - 1)
      let width = (totalText as NSString).size(withAttributes: [.font: numberFont]).width
      // Reserve the widest page number once so crossing 9 / 10 doesn't resize the track.
      for constraint in numberWidths { constraint.constant = ceil(width) }
    }
    let pageLabel = percent ? "%@" : data["pageLabel"] as? String ?? "%@"
    if pageLabelTemplate != pageLabel {
      pageLabelTemplate = pageLabel
      slider.accessibilityLabel = pageLabel.replacingOccurrences(of: "%@", with: "")
        .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters))
    }
    if directionChanged || countChanged {
      slider.semanticContentAttribute = reversed ? .forceRightToLeft : .forceLeftToRight
    }
    if countChanged {
      slider.maximumValue = Float(max(1, count - 1))
      slider.isEnabled = count > 1
    }
    if configurationChanged { awaitingIndex = nil }
    if index == awaitingIndex { awaitingIndex = nil }
    // Don't move the thumb in response to committed pages until the gesture finishes.
    let oldShownIndex = shownIndex
    if configurationChanged || !isPanning && !slider.isTracking && awaitingIndex == nil {
      shownIndex = index
      if slider.value != Float(index) {
        slider.setValue(Float(index), animated: false)
      }
    }
    if oldShownIndex != shownIndex || configurationChanged || localeChanged {
      updateNumbers()
    }
    let pages = (data["marks"] as? [Int] ?? []).filter { (0..<count).contains($0) }
    marks.accent = slider.minimumTrackTintColor ?? .white
    if pages != marks.pages { marks.pages = pages }
  }

  /// Where the thumb stands on `page`, or where it is now.
  private func thumbRect(at page: Int?) -> CGRect {
    let track = slider.trackRect(forBounds: slider.bounds)
    return slider.thumbRect(
      forBounds: slider.bounds, trackRect: track, value: page.map(Float.init) ?? slider.value)
  }

  /// The bookmarked page a tap at `x` means: the nearest mark in reach, unless it is on screen.
  private func bookmark(at x: CGFloat) -> Int? {
    let reach: CGFloat = 16
    let near = marks.pages.map { ($0, abs(thumbRect(at: $0).midX - x)) }.min { $0.1 < $1.1 }
    guard let near, near.1 <= reach, near.0 != shownIndex else { return nil }
    return near.0
  }

  @objc private func valueChanged() {
    let index = min(max(Int(slider.value.rounded()), 0), count - 1)
    guard index != shownIndex else { return }
    shownIndex = index
    updateNumbers()
    if !isPanning && !slider.isTracking { emitSeek() }
  }

  func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
    guard let pan = recognizer as? PageSliderPan, let origin = pan.origin,
          slider.isEnabled else { return false }
    let translation = pan.translation(in: slider)
    let velocity = pan.velocity(in: slider)
    guard abs(velocity.x) > abs(velocity.y) || abs(translation.x) > abs(translation.y) else {
      return false
    }
    let track = slider.trackRect(forBounds: slider.bounds)
    let thumb = slider.thumbRect(forBounds: slider.bounds, trackRect: track,
                                value: Float(shownIndex))
    // Keep an off-thumb tap as a tap and accept the full visible thumb.
    guard abs(origin.x - thumb.midX) <= max(22, thumb.width / 2 + 6) else { return false }
    let start = slider.thumbRect(forBounds: slider.bounds, trackRect: track, value: 0).midX
    let end = slider.thumbRect(forBounds: slider.bounds, trackRect: track,
                              value: slider.maximumValue).midX
    guard start != end else { return false }
    dragTrack = (start, end, origin.x - thumb.midX)
    isPanning = true
    return true
  }

  @objc private func dragThumb(_ pan: UIPanGestureRecognizer) {
    switch pan.state {
    case .began, .changed, .ended:
      guard let track = dragTrack else { return }
      let x = pan.location(in: slider).x - track.grab
      let fraction = min(max((x - track.start) / (track.end - track.start), 0), 1)
      slider.setValue(Float(fraction) * slider.maximumValue, animated: false)
      valueChanged()
      marks.thumbMoved()
      if pan.state == .ended {
        isPanning = false
        dragTrack = nil
        finishTracking()
      }
    case .cancelled, .failed:
      isPanning = false
      dragTrack = nil
      cancelTracking()
    default:
      break
    }
  }

  @objc private func seekToTap(_ tap: UITapGestureRecognizer) {
    guard slider.isEnabled else { return }
    let track = slider.trackRect(forBounds: slider.bounds)
    let start = slider.thumbRect(forBounds: slider.bounds, trackRect: track, value: 0).midX
    let end = slider.thumbRect(forBounds: slider.bounds, trackRect: track,
                              value: slider.maximumValue).midX
    guard start != end else { return }
    let x = tap.location(in: slider).x
    let thumb = slider.thumbRect(forBounds: slider.bounds, trackRect: track, value: slider.value)
      .insetBy(dx: -6, dy: 0)
    guard !(thumb.minX...thumb.maxX).contains(x) else { return }
    if let page = bookmark(at: x) {
      shownIndex = page
      awaitingIndex = page
      slider.setValue(Float(page), animated: false)
      updateNumbers()
      channel.invokeMethod("mark", arguments: page)
      return
    }
    let fraction = (x - start) / (end - start)
    let target = min(max(Float(fraction), 0), 1) * slider.maximumValue
    slider.setValue(target.rounded(), animated: false)
    finishTracking()
  }

  private func finishTracking() {
    valueChanged()
    slider.setValue(Float(shownIndex), animated: false)
    emitSeek()
  }

  private func emitSeek() {
    guard shownIndex != (awaitingIndex ?? committedIndex) else { return }
    let requested = shownIndex
    awaitingIndex = requested
    channel.invokeMethod("seek", arguments: requested)
  }

  private func cancelTracking() {
    shownIndex = awaitingIndex ?? committedIndex
    slider.setValue(Float(shownIndex), animated: false)
    updateNumbers()
  }

  /// The page at `index`, or a book's percent.
  private func label(_ index: Int) -> String {
    let value = percent ? index : index + 1
    let number = numbers.string(from: NSNumber(value: value)) ?? "\(value)"
    return percent ? "\(number)%" : number
  }

  private func updateNumbers() {
    let current = label(shownIndex)
    let firstText = reversed ? totalText : current
    let lastText = reversed ? current : totalText
    if first.text != firstText { first.text = firstText }
    if last.text != lastText { last.text = lastText }
    slider.accessibilityValue = "\(current) / \(totalText)"
    marks.current = shownIndex
    marks.thumbMoved()
  }
}

/// A small bookmark on the slider for each bookmarked page. Those under the thumb wait until it
/// moves on; the page on screen has its own on the thumb, in the slider's colour.
private final class BookmarkMarks: UIView {
  var pages: [Int] = [] { didSet { setNeedsDisplay() } }
  var current = 0
  var accent = UIColor.white

  /// The bar runs down the side, turned a quarter clockwise.
  var turned = false

  /// The thumb's place on a page, or now.
  var place: (Int?) -> CGRect? = { _ in nil }

  private static let size = CGSize(width: 14, height: 20)
  private static let dark = UIColor(red: 0.106, green: 0.106, blue: 0.118, alpha: 1)

  init() {
    super.init(frame: .zero)
    isOpaque = false
    backgroundColor = .clear
    isUserInteractionEnabled = false
    isAccessibilityElement = false
    contentMode = .redraw
  }

  required init?(coder: NSCoder) { nil }

  func thumbMoved() {
    if !pages.isEmpty { setNeedsDisplay() }
  }

  override func draw(_ rect: CGRect) {
    guard let context = UIGraphicsGetCurrentContext(), let thumb = place(nil) else { return }
    var last: CGFloat?
    for page in pages where page != current {
      guard let x = place(page)?.midX else { continue }
      if thumb.insetBy(dx: -3, dy: 0).minX...thumb.insetBy(dx: -3, dy: 0).maxX ~= x { continue }
      if let last, abs(x - last) < 3 { continue }
      last = x
      draw(at: x, fill: .white, edge: Self.dark, in: context)
    }
    if pages.contains(current) {
      draw(at: thumb.midX, fill: accent, edge: Self.dark, in: context)
    }
  }

  private func draw(at x: CGFloat, fill: UIColor, edge: UIColor, in context: CGContext) {
    context.saveGState()
    context.translateBy(x: x, y: bounds.midY)
    if turned { context.rotate(by: -.pi / 2) }
    context.translateBy(x: -Self.size.width / 2, y: -Self.size.height / 2)
    context.scaleBy(x: Self.size.width / 12, y: Self.size.width / 12)
    Self.shape.lineWidth = 1.6
    Self.shape.lineJoinStyle = .round
    fill.setFill()
    Self.shape.fill()
    edge.setStroke()
    Self.shape.stroke()
    context.restoreGState()
  }

  private static let shape: UIBezierPath = {
    let path = UIBezierPath()
    path.move(to: CGPoint(x: 2, y: 3.2))
    path.addArc(
      withCenter: CGPoint(x: 3.7, y: 3.2), radius: 1.7, startAngle: .pi, endAngle: 1.5 * .pi,
      clockwise: true)
    path.addLine(to: CGPoint(x: 8.3, y: 1.5))
    path.addArc(
      withCenter: CGPoint(x: 8.3, y: 3.2), radius: 1.7, startAngle: 1.5 * .pi, endAngle: 2 * .pi,
      clockwise: true)
    path.addLine(to: CGPoint(x: 10, y: 15))
    path.addLine(to: CGPoint(x: 6, y: 11.8))
    path.addLine(to: CGPoint(x: 2, y: 15))
    path.close()
    return path
  }()
}

/// Holds the glass capsule. A vertical bar lays the horizontal capsule out
/// along its height and turns it a quarter clockwise, so the first page sits
/// at the top; the slider keeps its own coordinates, so its touch handling
/// is unchanged.
private final class SliderHost: UIView {
  weak var surface: UIView?
  var vertical = false

  override func layoutSubviews() {
    super.layoutSubviews()
    guard let surface else { return }
    let size = bounds.size
    surface.transform = .identity
    surface.bounds = CGRect(
      origin: .zero,
      size: vertical ? CGSize(width: size.height, height: size.width) : size)
    surface.center = CGPoint(x: bounds.midX, y: bounds.midY)
    if vertical { surface.transform = CGAffineTransform(rotationAngle: .pi / 2) }
  }
}

private final class PageSliderPan: UIPanGestureRecognizer {
  private(set) var origin: CGPoint?

  override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
    if origin == nil { origin = touches.first?.location(in: view) }
    super.touchesBegan(touches, with: event)
  }

  override func reset() {
    super.reset()
    origin = nil
  }
}

@available(iOS 26.0, *)
private final class PageSlider: UISlider {
  var onFinishTracking: (() -> Void)?
  var onCancelTracking: (() -> Void)?

  override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
    super.endTracking(touch, with: event)
    onFinishTracking?()
  }

  override func cancelTracking(with event: UIEvent?) {
    super.cancelTracking(with: event)
    onCancelTracking?()
  }

  override func accessibilityIncrement() { step(by: 1) }
  override func accessibilityDecrement() { step(by: -1) }

  private func step(by delta: Float) {
    guard isEnabled else { return }
    setValue(value.rounded() + delta, animated: false)
    sendActions(for: .valueChanged)
  }
}
