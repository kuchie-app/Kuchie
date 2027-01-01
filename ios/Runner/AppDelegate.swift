import Flutter
import ImageIO
import UIKit
import UniformTypeIdentifiers
import workmanager_apple

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let mihonRuntimeToken = UUID().uuidString + UUID().uuidString

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    // Sync's background refresh (lib/src/features/sync/controller/
    // sync_background.dart). The handler must be registered before launch
    // finishes; Dart schedules the task while sync is on.
    WorkmanagerPlugin.setPluginRegistrantCallback { registry in
      GeneratedPluginRegistrant.register(with: registry)
    }
    WorkmanagerPlugin.registerPeriodicTask(
      withIdentifier: "app.kuchie.reader.sync",
      earliestBeginInSeconds: NSNumber(value: 30 * 60))
    FlutterScrollViewEdges.hide()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "AppleAppIconBridge") {
      AppleAppIconBridge.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PageTranslationBridge") {
      PageTranslationBridge.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PageStripsBridge") {
      PageStripsBridge.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PageCleanBridge") {
      PageCleanBridge.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "FilesBridge") {
      FilesBridge.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "OpenedFiles") {
      OpenedFiles.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "ReadingWidgetBridge") {
      ReadingWidgetBridge.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "AppleLiquidGlassTabBar") {
      AppleLiquidGlassTabBarFactory.register(with: registrar)
    }
    if #available(iOS 26.0, *),
       let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "AppleGlassSearch") {
      AppleGlassSearchFactory.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "AppleGlassSegments") {
      AppleGlassSegmentsFactory.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "AppleGlassToolbar") {
      AppleGlassToolbarFactory.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "SideBarBridge") {
      SideBarBridge.register(with: registrar)
    }
    if #available(iOS 26.0, *),
       let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "AppleGlassReaderSlider") {
      AppleGlassReaderSliderFactory.register(with: registrar)
    }
    if #available(iOS 26.0, *),
       let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "AppleGlassSheet") {
      AppleGlassSheetFactory.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "InAppWebView") {
      InAppWebViewFactory.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "DownloadLiveActivityBridge") {
      DownloadLiveActivityBridge.register(with: registrar)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "MihonRuntimeBridge") {
      let channel = FlutterMethodChannel(
        name: "m_extension_server", binaryMessenger: registrar.messenger())
      channel.setMethodCallHandler(handleMihonRuntime)
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "PowerState") {
      let channel = FlutterMethodChannel(
        name: "kuchie/power", binaryMessenger: registrar.messenger())
      powerChannel = channel
      channel.setMethodCallHandler { call, result in
        if call.method == "isLowPowerModeEnabled" {
          result(ProcessInfo.processInfo.isLowPowerModeEnabled)
        } else {
          result(FlutterMethodNotImplemented)
        }
      }
      NotificationCenter.default.addObserver(
        forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main
      ) { [weak self] _ in
        self?.powerChannel?.invokeMethod(
          "lowPowerModeChanged", arguments: ProcessInfo.processInfo.isLowPowerModeEnabled)
      }
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "DeviceStorage") {
      let channel = FlutterMethodChannel(
        name: "kuchie/storage", binaryMessenger: registrar.messenger())
      channel.setMethodCallHandler { call, result in
        guard call.method == "capacity" else {
          result(FlutterMethodNotImplemented)
          return
        }
        // Asking can make the system look for purgeable files, so not on main.
        DispatchQueue.global(qos: .userInitiated).async {
          let values = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(
            forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey])
          let capacity: [String: Int]? = values.flatMap {
            guard let total = $0.volumeTotalCapacity,
                  let free = $0.volumeAvailableCapacityForImportantUsage
            else { return nil }
            return ["total": total, "free": Int(free)]
          }
          DispatchQueue.main.async { result(capacity) }
        }
      }
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "CoverThumbnail") {
      let channel = FlutterMethodChannel(
        name: "kuchie/cover_thumbnail", binaryMessenger: registrar.messenger())
      channel.setMethodCallHandler { call, result in
        guard call.method == "shrink",
              let arguments = call.arguments as? [String: Any],
              let path = arguments["path"] as? String
        else {
          result(FlutterMethodNotImplemented)
          return
        }
        let maxPixels = arguments["maxPixels"] as? Int ?? 600
        DispatchQueue.global(qos: .utility).async {
          let shrunk = AppDelegate.shrinkImage(atPath: path, maxPixels: maxPixels)
          DispatchQueue.main.async { result(shrunk) }
        }
      }
    }
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "BackgroundDownloads") {
      let channel = FlutterMethodChannel(
        name: "kuchie/background_downloads", binaryMessenger: registrar.messenger())
      backgroundDownloadsChannel = channel
      channel.setMethodCallHandler(handleBackgroundDownloads)
    }
  }

  /// Rewrites the image at [path] at most [maxPixels] on its longer side:
  /// JPEG, or PNG when it has transparency. False when it was already that
  /// small or isn't an image ImageIO reads; the file is then left as is.
  static func shrinkImage(atPath path: String, maxPixels: Int) -> Bool {
    let url = URL(fileURLWithPath: path)
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil)
            as? [CFString: Any],
          let width = properties[kCGImagePropertyPixelWidth] as? Int,
          let height = properties[kCGImagePropertyPixelHeight] as? Int,
          max(width, height) > maxPixels
    else { return false }
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceCreateThumbnailWithTransform: true,
      kCGImageSourceThumbnailMaxPixelSize: maxPixels,
    ]
    guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    else { return false }
    let alpha = image.alphaInfo
    let opaque = alpha == .none || alpha == .noneSkipFirst || alpha == .noneSkipLast
    let type = opaque ? UTType.jpeg : UTType.png
    let data = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(
      data as CFMutableData, type.identifier as CFString, 1, nil)
    else { return false }
    CGImageDestinationAddImage(
      destination, image,
      [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
    guard CGImageDestinationFinalize(destination) else { return false }
    // Keep the original when the copy wouldn't save space.
    let original = (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? Int) ?? 0
    guard data.length < original else { return false }
    do {
      try (data as Data).write(to: url, options: .atomic)
      return true
    } catch {
      return false
    }
  }

  private var powerChannel: FlutterMethodChannel?
  private var backgroundDownloadsChannel: FlutterMethodChannel?
  private var backgroundDownloadTask: UIBackgroundTaskIdentifier = .invalid

  /// Asks iOS for the extra time it grants after Kuchie leaves the screen, so
  /// a running download can continue. When iOS takes the time back, Dart
  /// pauses the queue before the task ends.
  private func handleBackgroundDownloads(
    _ call: FlutterMethodCall, result: @escaping FlutterResult
  ) {
    switch call.method {
    case "begin":
      if backgroundDownloadTask == .invalid {
        backgroundDownloadTask = UIApplication.shared.beginBackgroundTask(
          withName: "Kuchie downloads"
        ) { [weak self] in
          guard let self else { return }
          self.backgroundDownloadsChannel?.invokeMethod("expired", arguments: nil)
          // Dart pauses synchronously enough; give it a moment, then release.
          DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            self.endBackgroundDownloadTask()
          }
        }
      }
      result(backgroundDownloadTask != .invalid)
    case "end":
      endBackgroundDownloadTask()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func endBackgroundDownloadTask() {
    guard backgroundDownloadTask != .invalid else { return }
    UIApplication.shared.endBackgroundTask(backgroundDownloadTask)
    backgroundDownloadTask = .invalid
  }

  #if targetEnvironment(simulator) && DEBUG
  /// The Mac-side runtime a Debug Simulator build uses, since the embedded
  /// OpenJDK has no Simulator slice. Launch environment variables win; without
  /// them the app reads the port and token that
  /// tool/qa/ensure_simulator_runtime.sh writes during the Xcode build.
  private static func simulatorRuntimeHost() -> (port: Int, token: String)? {
    func valid(_ port: Int?, _ token: String?) -> (port: Int, token: String)? {
      guard let port, (1...65535).contains(port), let token, token.count == 64,
            token.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
      return (port, token)
    }
    let environment = ProcessInfo.processInfo.environment
    if let host = valid(
      environment["KUCHIE_QA_EXTENSION_RUNTIME_PORT"].flatMap { Int($0) },
      environment["KUCHIE_QA_EXTENSION_RUNTIME_TOKEN"]) {
      return host
    }
    guard let home = environment["SIMULATOR_HOST_HOME"] else { return nil }
    let directory = URL(fileURLWithPath: home)
      .appendingPathComponent("development/kuchie-qa-extension-runtime", isDirectory: true)
    func read(_ name: String) -> String? {
      (try? String(contentsOf: directory.appendingPathComponent(name), encoding: .utf8))?
        .trimmingCharacters(in: .whitespacesAndNewlines)
    }
    return valid(read("runtime.port").flatMap { Int($0) }, read("runtime.token"))
  }
  #endif

  private func handleMihonRuntime(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "startServer":
      #if targetEnvironment(simulator) && DEBUG
      if let host = Self.simulatorRuntimeHost() {
        result(["port": host.port, "token": host.token])
        return
      }
      #endif
      // Zero and the APK converter start lazily, on the first extension request.
      let token = mihonRuntimeToken
      MihonRuntimeBridge.start(onPort: 0, token: token) { port, error in
        if let error {
          result(FlutterError(
            code: "mihon_runtime_unavailable", message: error.localizedDescription, details: nil))
        } else {
          result(["port": port, "token": token])
        }
      }
    case "stopServer":
      MihonRuntimeBridge.stop { error in
        if let error {
          result(FlutterError(
            code: "mihon_runtime_stop_failed", message: error.localizedDescription, details: nil))
        } else {
          result(nil)
        }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }
}

/// While VoiceOver or a similar feature is on, Flutter keeps an empty scroll view over every list.
/// In an app built with the iOS 27 SDK, iOS blurs the status bar's area under one that reaches the
/// top of the screen. Kuchie draws its own blur there, so theirs stays off.
private enum FlutterScrollViewEdges {
  static func hide() {
    guard #available(iOS 26.0, *), let type = NSClassFromString("FlutterSemanticsScrollView")
    else { return }
    let selector = #selector(UIView.didMoveToSuperview)
    typealias Moved = @convention(c) (UIView, Selector) -> Void
    guard let original = class_getMethodImplementation(type, selector) else { return }
    let moved = unsafeBitCast(original, to: Moved.self)
    let block: @convention(block) (UIScrollView) -> Void = { view in
      moved(view, selector)
      view.topEdgeEffect.isHidden = true
      view.bottomEdgeEffect.isHidden = true
      view.leftEdgeEffect.isHidden = true
      view.rightEdgeEffect.isHidden = true
    }
    // Added to Flutter's class alone; other scroll views keep UIScrollView's own.
    class_addMethod(type, selector, imp_implementationWithBlock(block), "v@:")
  }
}
