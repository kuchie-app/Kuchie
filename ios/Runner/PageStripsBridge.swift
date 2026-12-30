import Flutter
import ImageIO

/// Cuts a page taller than the GPU takes into strips for the long strip
/// reader, as ImageBridge.kt does on Android.
///
/// The system decodes such a page many times faster than Dart. Each strip
/// opens the page again, so its full pixels are not kept between strips.
final class PageStripsBridge {
  /// One strip at a time: each holds the decoded page while it is cut.
  private static let worker = DispatchQueue(label: "app.kuchie.page-strips", qos: .userInitiated)

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "kuchie/page_strips", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { call, result in
      guard call.method == "decodeStrip" else {
        result(FlutterMethodNotImplemented)
        return
      }
      let arguments = call.arguments as? [String: Any]
      worker.async {
        let strip = autoreleasepool { () -> [String: Any]? in
          guard let path = arguments?["path"] as? String,
                let top = arguments?["top"] as? Int,
                let height = arguments?["height"] as? Int,
                let (rgba, width) = cutStrip(path: path, top: top, height: height)
          else { return nil }
          return ["rgba": FlutterStandardTypedData(bytes: rgba), "width": width, "height": height]
        }
        DispatchQueue.main.async {
          result(strip ?? FlutterError(code: "strip_failed", message: nil, details: nil))
        }
      }
    }
  }

  /// Rows `top` to `top + height` of the page as RGBA, and its width.
  private static func cutStrip(path: String, top: Int, height: Int) -> (Data, Int)? {
    let uncached = [kCGImageSourceShouldCache: false] as CFDictionary
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, uncached),
          let page = CGImageSourceCreateImageAtIndex(source, 0, uncached),
          top >= 0, (1...4096).contains(height), top + height <= page.height,
          let strip = page.cropping(to: CGRect(x: 0, y: top, width: page.width, height: height)),
          let colors = CGColorSpace(name: CGColorSpace.sRGB)
    else { return nil }
    let width = page.width
    var rgba = Data(count: width * height * 4)
    let drawn = rgba.withUnsafeMutableBytes { pixels -> Bool in
      guard let context = CGContext(
        data: pixels.baseAddress, width: width, height: height, bitsPerComponent: 8,
        bytesPerRow: width * 4, space: colors,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return false }
      context.setBlendMode(.copy)
      context.interpolationQuality = .none
      context.draw(strip, in: CGRect(x: 0, y: 0, width: width, height: height))
      return true
    }
    return drawn ? (rgba, width) : nil
  }
}
