import Flutter
import ImageIO

/// Cuts a page taller than the GPU takes into strips for the long strip
/// reader, as ImageBridge.kt does on Android.
///
/// The system decodes such a page many times faster than Dart, but always from
/// its start. So more rows than asked for are decoded at once and kept until
/// their strips have been handed out; the page's full pixels are not.
final class PageStripsBridge {
  private struct Band {
    let path: String
    let rows: Range<Int>
    let width: Int
    let rgba: Data
    /// Rows still to be handed out.
    var left: Int
  }

  private static let bandRows = 4096

  /// One strip at a time: the page is held decoded while a band is cut.
  private static let worker = DispatchQueue(label: "app.kuchie.page-strips", qos: .userInitiated)

  /// Only used on `worker`.
  private static var band: Band?

  static func register(with registrar: FlutterPluginRegistrar) {
    // With a background queue the reply is packed off the main thread too,
    // where scrolling runs.
    let messenger = registrar.messenger()
    let channel = FlutterMethodChannel(
      name: "kuchie/page_strips", binaryMessenger: messenger,
      codec: FlutterStandardMethodCodec.sharedInstance(),
      taskQueue: messenger.makeBackgroundTaskQueue?())
    channel.setMethodCallHandler { call, result in
      let arguments = call.arguments as? [String: Any]
      let path = arguments?["path"] as? String
      switch call.method {
      case "decodeStrip":
        worker.async {
          let reply = autoreleasepool { () -> [String: Any]? in
            guard let path,
                  let top = arguments?["top"] as? Int,
                  let height = arguments?["height"] as? Int,
                  let (rgba, width) = cutStrip(path: path, top: top, height: height)
            else { return nil }
            return ["rgba": FlutterStandardTypedData(bytes: rgba), "width": width, "height": height]
          }
          result(reply ?? FlutterError(code: "strip_failed", message: nil, details: nil))
        }
      case "release":
        worker.async {
          if band?.path == path { band = nil }
          result(nil)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// Rows `top` to `top + height` of the page as RGBA, and its width.
  private static func cutStrip(path: String, top: Int, height: Int) -> (Data, Int)? {
    guard top >= 0, (1...bandRows).contains(height) else { return nil }
    let rows = top..<(top + height)
    if band?.path != path || band?.rows.clamped(to: rows) != rows {
      band = nil
      band = decodeBand(path: path, around: rows)
    }
    guard let current = band else { return nil }
    let rowBytes = current.width * 4
    let start = (top - current.rows.lowerBound) * rowBytes
    let rgba = current.rgba.subdata(in: start..<(start + height * rowBytes))
    band?.left -= height
    if let left = band?.left, left <= 0 { band = nil }
    return (rgba, current.width)
  }

  /// The rows from the last multiple of `bandRows`, which hold `rows`.
  private static func decodeBand(path: String, around rows: Range<Int>) -> Band? {
    let uncached = [kCGImageSourceShouldCache: false] as CFDictionary
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, uncached),
          let page = CGImageSourceCreateImageAtIndex(source, 0, uncached),
          rows.upperBound <= page.height
    else { return nil }
    let top = rows.lowerBound / bandRows * bandRows
    let end = max(rows.upperBound, min(top + bandRows, page.height))
    let (width, height) = (page.width, end - top)
    guard let part = page.cropping(to: CGRect(x: 0, y: top, width: width, height: height)),
          let colors = CGColorSpace(name: CGColorSpace.sRGB)
    else { return nil }
    var rgba = Data(count: width * height * 4)
    let drawn = rgba.withUnsafeMutableBytes { pixels -> Bool in
      guard let context = CGContext(
        data: pixels.baseAddress, width: width, height: height, bitsPerComponent: 8,
        bytesPerRow: width * 4, space: colors,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return false }
      context.setBlendMode(.copy)
      context.interpolationQuality = .none
      context.draw(part, in: CGRect(x: 0, y: 0, width: width, height: height))
      return true
    }
    return drawn
      ? Band(path: path, rows: top..<end, width: width, rgba: rgba, left: height) : nil
  }
}
