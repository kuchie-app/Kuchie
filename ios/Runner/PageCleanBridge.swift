import CoreML
import CryptoKit
import Flutter
import ImageIO
import UIKit
import UniformTypeIdentifiers

/// Clean page translation: erases the original lettering so the translation
/// can be set as if it were the original.
///
/// Text on plain paper (speech bubbles, caption boxes) is painted over with
/// the paper's colour. Text over art is redrawn by MI-GAN (Core ML), which
/// is downloaded when the feature is turned on. The cleaned parts come back
/// as PNG patches, placed over the page by Flutter.
final class PageCleanBridge {
  private static let channelName = "kuchie/page_clean"
  /// One page at a time: the work is heavy and pages arrive in order.
  /// Text on plain paper takes a moment; redrawing art with the model takes
  /// seconds, so it has its own line and never holds plain pages up.
  private static let queue = DispatchQueue(label: "kuchie.page-clean", qos: .utility)
  /// The only queue that touches the model.
  private static let artQueue = DispatchQueue(label: "kuchie.page-clean.art", qos: .utility)

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: channelName, binaryMessenger: registrar.messenger())
    self.channel = channel
    channel.setMethodCallHandler { call, result in
      let arguments = call.arguments as? [String: Any]
      switch call.method {
      case "modelStatus":
        let id = modelID(arguments)
        result(FileManager.default.fileExists(atPath: compiledURL(id).path) ? "ready" : "missing")
      case "prepareModel":
        prepareModel(arguments, result: result)
      case "cancelModel":
        download?.cancel()
        result(nil)
      case "deleteModel":
        let id = modelID(arguments)
        artQueue.async {
          if loaded?.id == id { loaded = nil }
          try? FileManager.default.removeItem(at: compiledURL(id))
          DispatchQueue.main.async { result(nil) }
        }
      case "clean":
        clean(arguments, result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    NotificationCenter.default.addObserver(
      forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: nil
    ) { _ in
      artQueue.async { loaded = nil }
    }
  }

  // MARK: Model

  private static var modelDirectory: URL {
    let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    return support.appendingPathComponent("clean-translation", isDirectory: true)
  }

  /// The drawing models: MI-GAN (small, any device) and LaMa (neater,
  /// needs the Neural Engine and memory). Flutter names the one in use.
  private static func modelID(_ arguments: [String: Any]?) -> String {
    arguments?["model"] as? String == "lama" ? "lama" : "migan"
  }

  private static func compiledURL(_ id: String) -> URL {
    modelDirectory.appendingPathComponent(
      id == "lama" ? "LaMa.mlmodelc" : "MIGAN.mlmodelc", isDirectory: true)
  }

  /// Only touched on [artQueue].
  private static var loaded: (id: String, model: MLModel)?

  /// The rest are only touched on the main queue.
  private static var channel: FlutterMethodChannel?
  private static var download: URLSessionDownloadTask?
  private static var downloadWatch: NSKeyValueObservation?
  private static var sentPercent = -1

  private static func model(_ id: String) -> MLModel? {
    if let loaded, loaded.id == id { return loaded.model }
    loaded = nil
    let url = compiledURL(id)
    guard FileManager.default.fileExists(atPath: url.path) else { return nil }
    let configuration = MLModelConfiguration()
    configuration.computeUnits = .all
    guard let model = try? MLModel(contentsOf: url, configuration: configuration) else { return nil }
    loaded = (id, model)
    return model
  }

  /// Downloads the model, checks it against its SHA-256 and compiles it.
  private static func prepareModel(_ arguments: [String: Any]?, result: @escaping FlutterResult) {
    guard let address = arguments?["url"] as? String, let url = URL(string: address),
          let expected = (arguments?["sha256"] as? String)?.lowercased()
    else {
      result(FlutterError(code: "bad_arguments", message: nil, details: nil))
      return
    }
    let id = modelID(arguments)
    // The size when the server does not say it.
    let size = (arguments?["bytes"] as? NSNumber)?.int64Value ?? 0
    let task = URLSession.shared.downloadTask(with: url) { file, response, error in
      DispatchQueue.main.async {
        downloadWatch?.invalidate()
        downloadWatch = nil
        download = nil
      }
      func fail(_ code: String, _ message: String? = nil) {
        DispatchQueue.main.async { result(FlutterError(code: code, message: message, details: nil)) }
      }
      if (error as? URLError)?.code == .cancelled {
        fail("cancelled")
        return
      }
      guard error == nil, let file,
            let status = (response as? HTTPURLResponse)?.statusCode, status == 200
      else {
        fail("download_failed", error?.localizedDescription)
        return
      }
      guard let data = try? Data(contentsOf: file, options: .mappedIfSafe) else {
        fail("download_failed")
        return
      }
      let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
      guard digest == expected else {
        fail("bad_model", "checksum")
        return
      }
      artQueue.async {
        let manager = FileManager.default
        do {
          try manager.createDirectory(at: modelDirectory, withIntermediateDirectories: true)
          let raw = modelDirectory.appendingPathComponent("\(id).mlmodel")
          try? manager.removeItem(at: raw)
          try data.write(to: raw)
          let compiled = try MLModel.compileModel(at: raw)
          loaded = nil
          try? manager.removeItem(at: compiledURL(id))
          try manager.moveItem(at: compiled, to: compiledURL(id))
          try? manager.removeItem(at: raw)
          // The first load compiles for the Neural Engine (two minutes for
          // LaMa); done now, under "getting it ready", not on a page.
          _ = model(id)
          var directory = modelDirectory
          var values = URLResourceValues()
          values.isExcludedFromBackup = true
          try? directory.setResourceValues(values)
          DispatchQueue.main.async { result("ready") }
        } catch {
          fail("bad_model", "\(error)")
        }
      }
    }
    // Each whole percent received goes to Flutter.
    sentPercent = -1
    downloadWatch = task.observe(\.countOfBytesReceived) { task, _ in
      let total = task.countOfBytesExpectedToReceive > 0
        ? task.countOfBytesExpectedToReceive : size
      guard total > 0 else { return }
      let percent = Int(min(100, task.countOfBytesReceived * 100 / total))
      DispatchQueue.main.async {
        guard percent != sentPercent else { return }
        sentPercent = percent
        channel?.invokeMethod("modelProgress", arguments: Double(percent) / 100)
      }
    }
    download = task
    task.resume()
  }

  // MARK: Clean

  private static func clean(_ arguments: [String: Any]?, result: @escaping FlutterResult) {
    guard let arguments, let directory = arguments["dir"] as? String,
          let rawBlocks = arguments["blocks"] as? [[String: Any]]
    else {
      result(FlutterError(code: "bad_arguments", message: nil, details: nil))
      return
    }
    let rgba = (arguments["rgba"] as? FlutterStandardTypedData)?.data
    let width = arguments["width"] as? Int ?? 0
    let height = arguments["height"] as? Int ?? 0
    let path = arguments["path"] as? String
    let maxPixels = arguments["maxPixels"] as? Int ?? 8_000_000
    let inpaint = arguments["inpaint"] as? Bool ?? true
    let id = modelID(arguments)
    (inpaint ? artQueue : queue).async {
      let output: Any = autoreleasepool {
        let page: PageImage?
        if let rgba, width > 0, height > 0, rgba.count >= width * height * 4 {
          page = PageImage(rgba: rgba, width: width, height: height)
        } else if let path {
          page = PageImage(path: path, maxPixels: maxPixels)
        } else {
          page = nil
        }
        guard let page else {
          return FlutterError(code: "bad_image", message: nil, details: nil)
        }
        let blocks = rawBlocks.compactMap { BlockInput($0, width: page.width, height: page.height) }
        let cleaner = PageCleaner(page: page, model: inpaint ? model(id) : nil)
        return cleaner.run(blocks, directory: URL(fileURLWithPath: directory, isDirectory: true))
      }
      DispatchQueue.main.async { result(output) }
    }
  }
}

// MARK: - Page pixels

struct PageImage {
  /// Flutter's pixels are sRGB; decoding and the patches stay in it, so a
  /// patch matches the page around it exactly.
  static let sRGB = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

  var px: [UInt8]
  let width: Int
  let height: Int

  init(rgba: Data, width: Int, height: Int) {
    px = [UInt8](rgba.prefix(width * height * 4))
    self.width = width
    self.height = height
  }

  init?(path: String, maxPixels: Int) {
    let url = URL(fileURLWithPath: path) as CFURL
    guard let source = CGImageSourceCreateWithURL(url, nil),
          let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
          let w0 = properties[kCGImagePropertyPixelWidth] as? Int,
          let h0 = properties[kCGImagePropertyPixelHeight] as? Int, w0 > 0, h0 > 0
    else { return nil }
    let scale = min(1, (Double(maxPixels) / Double(w0 * h0)).squareRoot())
    let side = Int((Double(max(w0, h0)) * scale).rounded())
    let options: [CFString: Any] = [
      kCGImageSourceCreateThumbnailFromImageAlways: true,
      kCGImageSourceThumbnailMaxPixelSize: side,
      kCGImageSourceCreateThumbnailWithTransform: true,
    ]
    guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    else { return nil }
    width = image.width
    height = image.height
    px = [UInt8](repeating: 0, count: width * height * 4)
    let drawn: Bool = px.withUnsafeMutableBytes { buffer in
      guard let context = CGContext(
        data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
        bytesPerRow: width * 4, space: PageImage.sRGB,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
      ) else { return false }
      context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
      return true
    }
    if !drawn { return nil }
  }

  @inline(__always) func rgb(_ x: Int, _ y: Int) -> (Int, Int, Int) {
    let i = (y * width + x) * 4
    return (Int(px[i]), Int(px[i + 1]), Int(px[i + 2]))
  }

  @inline(__always) func gray(_ x: Int, _ y: Int) -> Int {
    let (r, g, b) = rgb(x, y)
    return (r * 299 + g * 587 + b * 114) / 1000
  }
}

/// Pixel rectangle, half open: x0..<x1, y0..<y1.
struct Box {
  var x0: Int, y0: Int, x1: Int, y1: Int
  var w: Int { x1 - x0 }
  var h: Int { y1 - y0 }
  var isEmpty: Bool { w <= 0 || h <= 0 }

  func inflated(_ d: Double, in page: PageImage) -> Box {
    let n = Int(d.rounded())
    return Box(x0: max(0, x0 - n), y0: max(0, y0 - n),
               x1: min(page.width, x1 + n), y1: min(page.height, y1 + n))
  }

  func union(_ o: Box) -> Box {
    Box(x0: min(x0, o.x0), y0: min(y0, o.y0), x1: max(x1, o.x1), y1: max(y1, o.y1))
  }

  func intersects(_ o: Box) -> Bool {
    x0 < o.x1 && o.x0 < x1 && y0 < o.y1 && o.y0 < y1
  }
}

struct BlockInput {
  let rect: Box
  let letters: [Box]
  /// Letter height in pixels, if the reader measured it.
  let letterSize: Double?
  let vertical: Bool

  init?(_ map: [String: Any], width: Int, height: Int) {
    func box(_ value: Any?) -> Box? {
      guard let v = value as? [Double], v.count == 4 else { return nil }
      let b = Box(
        x0: max(0, Int((v[0] * Double(width)).rounded(.down))),
        y0: max(0, Int((v[1] * Double(height)).rounded(.down))),
        x1: min(width, Int(((v[0] + v[2]) * Double(width)).rounded(.up))),
        y1: min(height, Int(((v[1] + v[3]) * Double(height)).rounded(.up)))
      )
      return b.isEmpty ? nil : b
    }
    guard let rect = box(map["r"]) else { return nil }
    self.rect = rect
    letters = ((map["g"] as? [Any]) ?? []).compactMap(box)
    letterSize = (map["s"] as? Double).map { $0 * Double(height) }
    vertical = map["v"] as? Bool ?? false
  }
}

// MARK: - Colour

typealias Lab = SIMD3<Float>

/// sRGB → CIE Lab on OpenCV's 8-bit scale (L 0–255, a and b offset by 128),
/// the scale the thresholds below were tuned on.
enum Colour {
  private static let linear: [Float] = (0..<256).map { i in
    let c = Float(i) / 255
    return c <= 0.04045 ? c / 12.92 : powf((c + 0.055) / 1.055, 2.4)
  }

  @inline(__always) static func lab(_ r: Int, _ g: Int, _ b: Int) -> Lab {
    let R = linear[r], G = linear[g], B = linear[b]
    let x = (0.412453 * R + 0.357580 * G + 0.180423 * B) / 0.950456
    let y = 0.212671 * R + 0.715160 * G + 0.072169 * B
    let z = (0.019334 * R + 0.119193 * G + 0.950227 * B) / 1.088754
    @inline(__always) func f(_ t: Float) -> Float { t > 0.008856 ? cbrtf(t) : 7.787 * t + 16 / 116 }
    let fx = f(x), fy = f(y), fz = f(z)
    let L = y > 0.008856 ? 116 * fy - 16 : 903.3 * y
    return Lab(L * 255 / 100, 500 * (fx - fy) + 128, 200 * (fy - fz) + 128)
  }

  @inline(__always) static func distance(_ a: Lab, _ b: Lab) -> Float {
    let d = a - b
    return (d * d).sum().squareRoot()
  }

  static func argb(_ r: Float, _ g: Float, _ b: Float) -> Int {
    func c(_ v: Float) -> Int { Int(max(0, min(255, v.rounded()))) }
    return Int(0xFF00_0000) | c(r) << 16 | c(g) << 8 | c(b)
  }
}

// MARK: - Masks

/// A binary mask over a crop, one byte per pixel.
struct Mask {
  let w: Int, h: Int
  var v: [UInt8]

  init(w: Int, h: Int) {
    self.w = w
    self.h = h
    v = [UInt8](repeating: 0, count: w * h)
  }

  var count: Int { v.reduce(0) { $0 + Int($1) } }
  var any: Bool { v.contains(1) }

  /// Square dilation of side [size] (odd), as two running windows.
  func dilated(_ size: Int) -> Mask {
    let r = size / 2
    if r <= 0 { return self }
    var rows = Mask(w: w, h: h)
    for y in 0..<h {
      var last = Int.min / 2
      // Distance to the nearest set pixel on the left, then on the right.
      var left = [Int](repeating: Int.max, count: w)
      for x in 0..<w {
        if v[y * w + x] == 1 { last = x }
        left[x] = x - last
      }
      last = Int.max / 2
      for x in stride(from: w - 1, through: 0, by: -1) {
        if v[y * w + x] == 1 { last = x }
        if min(left[x], last - x) <= r { rows.v[y * w + x] = 1 }
      }
    }
    var out = Mask(w: w, h: h)
    var up = [Int](repeating: Int.max, count: h)
    for x in 0..<w {
      var last = Int.min / 2
      for y in 0..<h {
        if rows.v[y * w + x] == 1 { last = y }
        up[y] = y - last
      }
      last = Int.max / 2
      for y in stride(from: h - 1, through: 0, by: -1) {
        if rows.v[y * w + x] == 1 { last = y }
        if min(up[y], last - y) <= r { out.v[y * w + x] = 1 }
      }
    }
    return out
  }

  /// Square erosion of side [size] (odd): what a [size] square fits in.
  func eroded(_ size: Int) -> Mask {
    var inverse = self
    for i in inverse.v.indices { inverse.v[i] ^= 1 }
    var out = inverse.dilated(size)
    for i in out.v.indices { out.v[i] ^= 1 }
    return out
  }

  static func & (a: Mask, b: Mask) -> Mask {
    var out = a
    for i in 0..<out.v.count { out.v[i] = a.v[i] & b.v[i] }
    return out
  }

  static func | (a: Mask, b: Mask) -> Mask {
    var out = a
    for i in 0..<out.v.count { out.v[i] = a.v[i] | b.v[i] }
    return out
  }
}

// MARK: - Cleaner

final class PageCleaner {
  private var page: PageImage
  private let model: MLModel?
  private let gray: Bool
  /// Rows that are all one tone across the page (gutters), found once.
  private lazy var gutterRows: [Bool] = (0..<page.height).map { gutterRow($0) }

  /// MI-GAN windows per page: each takes a moment, and memory on small
  /// devices.
  private let maxWindows = ProcessInfo.processInfo.physicalMemory < 3_500_000_000 ? 10 : 24
  private static let window = 512
  private static let pad = 48

  init(page: PageImage, model: MLModel?) {
    self.page = page
    self.model = model
    // A page with no colour gets no colour from the model either.
    var spread = 0, seen = 0
    let step = max(1, Int((Double(page.width * page.height) / 200_000).squareRoot()))
    for y in stride(from: 0, to: page.height, by: step) {
      for x in stride(from: 0, to: page.width, by: step) {
        let (r, g, b) = page.rgb(x, y)
        let m = (r + g + b) / 3
        spread += abs(r - m) + abs(g - m) + abs(b - m)
        seen += 3
      }
    }
    gray = seen == 0 || Double(spread) / Double(seen) < 4
  }

  private struct Work {
    let input: BlockInput
    let lh: Double
    let box: Box
    var flat = false
    var ink = 0xFF14_1414
    var rim = 0xFFFF_FFFF
    var paper = 0xFFFF_FFFF
    var erased = false
    /// The letters sat on a patch of one colour on plain paper (a title
    /// over a splash): the patch stays, and the letters need no outline.
    var onTone = false
    /// Brush letters, dry streaks through their strokes.
    var rough = false
    /// The letters' stroke width as a share of their height, if measured.
    var weight: Double?
    /// Art letters still to redraw, in page pixels (x, y).
    var art: [Int] = []
  }

  func run(_ blocks: [BlockInput], directory: URL) -> [String: Any] {
    var works = [Work]()
    var artMask = [UInt8]()
    for input in blocks {
      var work = classify(input)
      if work.flat {
        work.erased = true
      } else if model != nil {
        if artMask.isEmpty { artMask = [UInt8](repeating: 0, count: page.width * page.height) }
        for i in work.art { artMask[i] = 1 }
      }
      works.append(work)
    }
    var windows = 0
    if let model {
      for index in works.indices where !works[index].flat {
        windows = inpaint(works[index], mask: &artMask, model: model, windows: windows)
        works[index].erased = works[index].art.allSatisfy { artMask[$0] == 0 }
      }
    }
    let patches = writePatches(works.filter(\.erased).map { $0.box.inflated(12, in: page) }, to: directory)
    let pw = Double(page.width), ph = Double(page.height)
    return [
      "width": page.width,
      "height": page.height,
      "windows": windows,
      "blocks": works.map { work -> [String: Any] in
        var block: [String: Any] = [
          "flat": work.flat, "ink": work.ink, "rim": work.rim, "paper": work.paper, "erased": work.erased,
        ]
        if let weight = work.weight { block["weight"] = weight }
        if work.onTone { block["onTone"] = true }
        if work.rough { block["rough"] = true }
        if work.flat, let (inside, wide) = insideOf(work) {
          func json(_ b: Box) -> [Double] {
            [Double(b.x0) / pw, Double(b.y0) / ph, Double(b.w) / pw, Double(b.h) / ph]
          }
          block["inside"] = json(inside)
          if let wide, wide.w > inside.w { block["wide"] = json(wide) }
        }
        return block
      },
      "patches": patches,
    ]
  }

  // MARK: Bubble inside

  /// The empty inside of the bubble around a flat block, once its text is
  /// gone: the paper flooded out from the text up to the bubble's outline,
  /// and the largest box of the bubble's shape that fits in it. Nil when the
  /// paper runs on with no outline (a borderless caption, a white page).
  /// [wide] is the largest box of the text's own shape, grown from its
  /// middle: wider than the first in a tall oval around wide text.
  private func insideOf(_ work: Work) -> (Box, wide: Box?)? {
    let rect = work.input.rect
    let area = rect.inflated(Double(max(rect.w, rect.h)) * 1.5, in: page)
    let w = area.w, h = area.h
    guard w > 2, h > 2 else { return nil }
    let paper = Colour.lab((work.paper >> 16) & 0xFF, (work.paper >> 8) & 0xFF, work.paper & 0xFF)
    // 0 not looked at, 1 the bubble's paper, 2 something else.
    var state = [UInt8](repeating: 0, count: w * h)
    @inline(__always) func paperAt(_ i: Int) -> Bool {
      let (r, g, b) = page.rgb(area.x0 + i % w, area.y0 + i / w)
      return Colour.distance(Colour.lab(r, g, b), paper) < 14
    }
    var stack = [Int]()
    // Flooded from the words, not the text's whole box: a box around
    // lens-shaped text reaches past the outline into a bubble beside it.
    let seeds = work.input.letters.isEmpty ? [rect] : work.input.letters
    for seed in seeds {
      for y in stride(from: max(seed.y0, area.y0), to: min(seed.y1, area.y1), by: 1) {
        for x in stride(from: max(seed.x0, area.x0), to: min(seed.x1, area.x1), by: 1) {
          let i = (y - area.y0) * w + (x - area.x0)
          if state[i] != 0 { continue }
          state[i] = paperAt(i) ? 1 : 2
          if state[i] == 1 { stack.append(i) }
        }
      }
    }
    var filled = 0, sx = 0, sy = 0
    var bx0 = w, by0 = h, bx1 = 0, by1 = 0
    while let i = stack.popLast() {
      let x = i % w, y = i / w
      filled += 1
      sx += x
      sy += y
      bx0 = min(bx0, x); by0 = min(by0, y); bx1 = max(bx1, x + 1); by1 = max(by1, y + 1)
      // Paper reaching the edge of the search runs on: no outline holds it.
      // The page's own edge holds a bubble cut off by it.
      if (x == 0 && area.x0 > 0) || (y == 0 && area.y0 > 0)
        || (x == w - 1 && area.x1 < page.width) || (y == h - 1 && area.y1 < page.height) {
        return nil
      }
      // No array per pixel: this runs over the whole bubble.
      @inline(__always) func visit(_ n: Int) {
        guard state[n] == 0 else { return }
        state[n] = paperAt(n) ? 1 : 2
        if state[n] == 1 { stack.append(n) }
      }
      if x > 0 { visit(i - 1) }
      if x < w - 1 { visit(i + 1) }
      if y > 0 { visit(i - w) }
      if y < h - 1 { visit(i + w) }
    }
    guard filled > 0 else { return nil }
    // Pixels outside the paper, summed over areas, to test boxes quickly.
    var holes = [Int](repeating: 0, count: (w + 1) * (h + 1))
    for y in 0..<h {
      var row = 0
      for x in 0..<w {
        if state[y * w + x] != 1 { row += 1 }
        holes[(y + 1) * (w + 1) + x + 1] = holes[y * (w + 1) + x + 1] + row
      }
    }
    func holesIn(_ x0: Int, _ y0: Int, _ x1: Int, _ y1: Int) -> Int {
      holes[y1 * (w + 1) + x1] - holes[y0 * (w + 1) + x1] - holes[y1 * (w + 1) + x0] + holes[y0 * (w + 1) + x0]
    }
    // Grown from the paper's centre in the bubble's proportions; a few
    // stray dots (a missed accent, noise) do not stop it.
    func grow(_ cx: Double, _ cy: Double, _ hx: Double, _ hy: Double, from: Double, to: Double)
      -> (Int, Int, Int, Int)?
    {
      func box(_ s: Double) -> (Int, Int, Int, Int) {
        (max(0, Int(cx - hx * s)), max(0, Int(cy - hy * s)), min(w, Int(cx + hx * s) + 1), min(h, Int(cy + hy * s) + 1))
      }
      func fits(_ s: Double) -> Bool {
        let (x0, y0, x1, y1) = box(s)
        let size = (x1 - x0) * (y1 - y0)
        guard size > 0, Double(holesIn(x0, y0, x1, y1)) <= Double(size) * 0.02 else { return false }
        // Its corners on the paper too: in a round bubble the box stays
        // inside the curve, so lettering in it never touches the outline.
        let c = max(1, min(x1 - x0, y1 - y0) / 16)
        return [(x0, y0), (x1 - c, y0), (x0, y1 - c), (x1 - c, y1 - c)].allSatisfy { x, y in
          holesIn(x, y, x + c, y + c) * 2 <= c * c
        }
      }
      var low = from, high = to
      guard fits(low) else { return nil }
      for _ in 0..<10 {
        let mid = (low + high) / 2
        if fits(mid) { low = mid } else { high = mid }
      }
      return box(low)
    }
    let tx = Double(rect.x0 + rect.x1) / 2 - Double(area.x0)
    let ty = Double(rect.y0 + rect.y1) / 2 - Double(area.y0)
    var found = grow(
      Double(sx) / Double(filled), Double(sy) / Double(filled),
      Double(bx1 - bx0) / 2, Double(by1 - by0) / 2, from: 0.2, to: 1.0)
    // Bubbles joined into one shape share their paper: grown from the
    // middle of all of it, the box lands in another lobe. Then it grows
    // from this text's own middle, in its proportions, up to its outline.
    if found.map({ !(Double($0.0) <= tx && tx <= Double($0.2) && Double($0.1) <= ty && ty <= Double($0.3)) }) ?? true {
      found = grow(tx, ty, Double(rect.w) / 2, Double(rect.h) / 2, from: 0.5, to: 4.0) ?? found
    }
    func onPage(_ b: (Int, Int, Int, Int)) -> Box {
      Box(x0: area.x0 + b.0, y0: area.y0 + b.1, x1: area.x0 + b.2, y1: area.y0 + b.3)
    }
    guard let found else { return nil }
    let wide = grow(tx, ty, Double(rect.w) / 2, Double(rect.h) / 2, from: 0.5, to: 4.0)
    return (onPage(found), wide.map(onPage))
  }

  // MARK: Classify and erase one block

  private func labCrop(_ box: Box) -> [Lab] {
    var out = [Lab](repeating: .zero, count: box.w * box.h)
    for y in 0..<box.h {
      for x in 0..<box.w {
        let (r, g, b) = page.rgb(box.x0 + x, box.y0 + y)
        out[y * box.w + x] = Colour.lab(r, g, b)
      }
    }
    return out
  }

  /// Paper: the most common lightness in [lab], its median colour, and the
  /// median RGB of those same pixels.
  private func paperOf(_ lab: [Lab], box: Box) -> (Lab, (Float, Float, Float)) {
    var histogram = [Int](repeating: 0, count: 64)
    for p in lab { histogram[min(63, max(0, Int(p.x) / 4))] += 1 }
    let peak = histogram.indices.max { histogram[$0] < histogram[$1] } ?? 63
    var ls = [Float](), as_ = [Float](), bs = [Float](), rs = [Float](), gs = [Float](), bls = [Float]()
    let step = max(1, lab.count / 40_000)
    for i in stride(from: 0, to: lab.count, by: step) where min(63, max(0, Int(lab[i].x) / 4)) == peak {
      ls.append(lab[i].x); as_.append(lab[i].y); bs.append(lab[i].z)
      let (r, g, b) = page.rgb(box.x0 + i % box.w, box.y0 + i / box.w)
      rs.append(Float(r)); gs.append(Float(g)); bls.append(Float(b))
    }
    return (Lab(median(ls), median(as_), median(bs)), (median(rs), median(gs), median(bls)))
  }

  private func median(_ values: [Float]) -> Float {
    if values.isEmpty { return 0 }
    let sorted = values.sorted()
    return sorted[sorted.count / 2]
  }

  /// Letter height from the rows (columns for vertical text) that hold ink.
  private func measureLetters(_ input: BlockInput) -> Double {
    let box = input.rect
    let lab = labCrop(box)
    let (paper, _) = paperOf(lab, box: box)
    let along = input.vertical ? box.w : box.h
    let across = input.vertical ? box.h : box.w
    var runs = [Int](), run = 0
    for i in 0..<along {
      var ink = 0
      for j in 0..<across {
        let p = input.vertical ? lab[j * box.w + i] : lab[i * box.w + j]
        if Colour.distance(p, paper) > 18 { ink += 1 }
      }
      if ink > 0 {
        run += 1
      } else if run > 0 {
        runs.append(run)
        run = 0
      }
    }
    if run > 0 { runs.append(run) }
    let tall = runs.filter { $0 >= 3 }.sorted()
    guard !tall.isEmpty else { return Double(min(box.w, box.h)) }
    return Double(tall[tall.count / 2])
  }

  private func classify(_ input: BlockInput) -> Work {
    let lh = max(4, input.letterSize ?? measureLetters(input))
    let box = input.rect.inflated(lh * 0.3, in: page)
    var work = Work(input: input, lh: lh, box: box)
    let lab = labCrop(box)
    let (paper, paperRGB) = paperOf(lab, box: box)
    work.paper = Colour.argb(paperRGB.0, paperRGB.1, paperRGB.2)

    var off = Mask(w: box.w, h: box.h)
    for i in lab.indices where Colour.distance(lab[i], paper) > 18 { off.v[i] = 1 }
    let between = off.dilated(max(3, Int(lh * 0.15)) | 1)
    var free = 0, calmCount = 0
    for i in lab.indices where between.v[i] == 0 {
      free += 1
      if Colour.distance(lab[i], paper) < 12 { calmCount += 1 }
    }
    let calm = free > lab.count / 5 ? Double(calmCount) / Double(free) : 0

    func letters(_ margin: Double) -> Mask {
      var mask = Mask(w: box.w, h: box.h)
      for l in input.letters.isEmpty ? [input.rect] : input.letters {
        let b = l.inflated(margin, in: page)
        // Strides: a word read outside its block's box leaves nothing here,
        // and a range from a higher to a lower number ends the app.
        for y in stride(from: max(b.y0, box.y0), to: min(b.y1, box.y1), by: 1) {
          for x in stride(from: max(b.x0, box.x0), to: min(b.x1, box.x1), by: 1) {
            mask.v[(y - box.y0) * box.w + (x - box.x0)] = 1
          }
        }
      }
      return mask
    }

    // A bubble's paper runs on past the text unchanged; a floor or sky
    // that only looks plain between outlined letters does not.
    let ring = box.inflated(max(3, lh * 0.3), in: page)
    var rl = [Float](), ra = [Float](), rb = [Float]()
    let ringStep = max(1, (ring.w * ring.h) / 30_000)
    var k = 0
    for y in ring.y0..<ring.y1 {
      for x in ring.x0..<ring.x1 {
        if x >= box.x0 && x < box.x1 && y >= box.y0 && y < box.y1 { continue }
        k += 1
        if k % ringStep != 0 { continue }
        let (r, g, b) = page.rgb(x, y)
        let p = Colour.lab(r, g, b)
        rl.append(p.x); ra.append(p.y); rb.append(p.z)
      }
    }
    let ringPaper = Lab(median(rl), median(ra), median(rb))
    work.flat = calm > 0.93 && !rl.isEmpty && Colour.distance(ringPaper, paper) < 3.5

    var mask = Mask(w: box.w, h: box.h)
    var keep = Mask(w: box.w, h: box.h)
    var strokes: Mask?
    if work.flat {
      // On plain paper anything off it near the words goes, faint
      // anti-aliasing included: a ghost of a letter shows on flat paper.
      var faint = Mask(w: box.w, h: box.h)
      for i in lab.indices where Colour.distance(lab[i], paper) > 10 { faint.v[i] = 1 }
      let tight = letters(lh * 0.1)
      let found = outlines(faint, box: box, tight: tight)
      keep = found.keep
      mask = faint & letters(lh * 0.3)
      for i in mask.v.indices where keep.v[i] == 1 { mask.v[i] = 0 }
      // Letters over a tone that is not the paper (grey beside dark hair, a
      // splash of colour under a title) would leave a block of paper colour
      // in their boxes: the art's way redraws them instead. Only a thick
      // patch counts: an outline, or letters fused to it, are lines that an
      // erosion wipes out.
      let size = max(9, Int(lh * 0.35)) | 1
      let most = lh * lh * 0.4
      if Double((found.whole.eroded(size) & tight).count) > most {
        work.flat = false
      } else if Double(faint.count) > most,
                case let thick = faint.eroded(size) & tight, Double(thick.count) > most {
        // A patch of its own under the letters (a splash of colour under a
        // title), not art running on past them: the letters are the colour
        // that is neither paper nor patch. With no such colour (a black
        // shape among black letters) the block stays plain.
        var tone = [Lab]()
        let step = max(1, thick.count / 20_000)
        var n = 0
        for i in thick.v.indices where thick.v[i] == 1 {
          n += 1
          if n % step == 0 { tone.append(lab[i]) }
        }
        let patch = Lab(median(tone.map(\.x)), median(tone.map(\.y)), median(tone.map(\.z)))
        strokes = lettersOver(patch, paper: paper, lab: lab, within: letters(lh * 0.3), lh: lh)
        work.flat = strokes == nil
        work.onTone = strokes != nil
      }
      if !work.flat { keep = Mask(w: box.w, h: box.h) }
    }
    if !work.flat {
      mask = strokes ?? glyphMask(lab, box: box, lh: lh) & letters(lh * 0.15)
    }
    (work.ink, work.rim) = inkAndRim(lab, mask: mask, box: box, paper: paper)
    work.weight = strokeWeight(lab, mask: mask, work: work, paper: paper)
    if work.onTone {
      // Brush letters: dry streaks split each stroke into thin runs; closed
      // over them, the strokes have the brush's width.
      let c = max(3, Int(lh * 0.08)) | 1
      if let raw = middleRun(mask), let closed = middleRun(mask.dilated(c).eroded(c)) {
        work.weight = Double(closed) / lh
        work.rough = Double(closed) > Double(raw) * 1.5
      }
    }

    if work.flat {
      let strokes = mask
      mask = strokes.dilated(5)
      // JPEG ringing and soft edges reach a few pixels past the strokes,
      // barely off the paper: left there they trace the old letters in
      // grey. Near the paper they go too; painting them changes nothing else.
      let halo = strokes.dilated(max(13, Int(lh * 0.3)) | 1)
      for i in mask.v.indices where mask.v[i] == 0 && halo.v[i] == 1
        && Colour.distance(lab[i], paper) < 16 { mask.v[i] = 1 }
      // The bubble's outline and the art past it stay, however near.
      for i in mask.v.indices where keep.v[i] == 1 { mask.v[i] = 0 }
      let r = UInt8(paperRGB.0.rounded()), g = UInt8(paperRGB.1.rounded()), b = UInt8(paperRGB.2.rounded())
      for i in mask.v.indices where mask.v[i] == 1 {
        let p = ((box.y0 + i / box.w) * page.width + box.x0 + i % box.w) * 4
        page.px[p] = r
        page.px[p + 1] = g
        page.px[p + 2] = b
      }
    } else {
      mask = mask.dilated(min(11, max(5, Int(lh * 0.25))) | 1)
      for i in mask.v.indices where mask.v[i] == 1 {
        work.art.append((box.y0 + i / box.w) * page.width + box.x0 + i % box.w)
      }
    }
    return work
  }

  /// How far [p] is from every blend of [a] and [b]: small for either, or a
  /// soft edge between them.
  @inline(__always) private func offBlend(_ p: Lab, _ a: Lab, _ b: Lab) -> Float {
    let ab = b - a
    let length = (ab * ab).sum()
    let t = length > 0 ? max(0, min(1, ((p - a) * ab).sum() / length)) : 0
    return Colour.distance(p, a + ab * t)
  }

  /// Letters over a patch of one colour on plain paper (a title over a
  /// splash): the colour that is neither, with its soft edges into either.
  /// Nil when no such colour stands out.
  private func lettersOver(_ patch: Lab, paper: Lab, lab: [Lab], within: Mask, lh: Double) -> Mask? {
    var l = [Float](), a = [Float](), b = [Float]()
    for i in lab.indices where within.v[i] == 1 && offBlend(lab[i], paper, patch) > 50 {
      l.append(lab[i].x); a.append(lab[i].y); b.append(lab[i].z)
    }
    guard Double(l.count) > lh * lh * 0.1 else { return nil }
    let ink = Lab(median(l), median(a), median(b))
    var mask = Mask(w: within.w, h: within.h)
    for i in lab.indices where within.v[i] == 1 {
      let p = lab[i]
      if offBlend(p, paper, patch) > 24 && min(offBlend(p, ink, paper), offBlend(p, ink, patch)) < 16 {
        mask.v[i] = 1
      }
    }
    return mask
  }

  /// What is off the paper but no letter: shapes that run out of the crop
  /// (an outline, the art past it) or lie mostly outside the letters' own
  /// boxes (an outline circling a short text), widened by one pixel so
  /// anti-aliasing beside an outline stays too. Inside a letter's own box
  /// nothing is kept: a letter touching the outline still goes. [whole] is
  /// those shapes as found, letter boxes and all.
  private func outlines(_ off: Mask, box: Box, tight: Mask) -> (keep: Mask, whole: Mask) {
    let w = off.w, h = off.h
    var label = [Int32](repeating: -1, count: w * h)
    var keep = Mask(w: w, h: h)
    var whole = Mask(w: w, h: h)
    var stack = [Int]()
    var members = [Int]()
    // A side on the page's own edge is no way out: letters may sit there.
    let openLeft = box.x0 > 0, openTop = box.y0 > 0
    let openRight = box.x1 < page.width, openBottom = box.y1 < page.height
    var next: Int32 = 0
    for start in off.v.indices where off.v[start] == 1 && label[start] < 0 {
      label[start] = next
      stack.append(start)
      members.removeAll(keepingCapacity: true)
      var out = false, inside = 0
      while let i = stack.popLast() {
        members.append(i)
        let x = i % w, y = i / w
        if (x == 0 && openLeft) || (y == 0 && openTop)
          || (x == w - 1 && openRight) || (y == h - 1 && openBottom) { out = true }
        if tight.v[i] == 1 { inside += 1 }
        for dy in -1...1 {
          let ny = y + dy
          if ny < 0 || ny >= h { continue }
          for dx in -1...1 {
            let nx = x + dx
            if nx < 0 || nx >= w { continue }
            let j = ny * w + nx
            if off.v[j] == 1 && label[j] < 0 {
              label[j] = next
              stack.append(j)
            }
          }
        }
      }
      next += 1
      if out || inside * 2 < members.count {
        for i in members {
          whole.v[i] = 1
          if tight.v[i] == 0 { keep.v[i] = 1 }
        }
      }
    }
    guard keep.any else { return (keep, whole) }
    keep = keep.dilated(3)
    for i in keep.v.indices where tight.v[i] == 1 { keep.v[i] = 0 }
    return (keep, whole)
  }

  /// The letters, pixel by pixel: what stands out from a background
  /// estimate wide enough to wipe out the strokes. Weak rims count when they
  /// touch a strong stroke, and so do the strokes' own colours near one.
  private func glyphMask(_ lab: [Lab], box: Box, lh: Double) -> Mask {
    let w = box.w, h = box.h
    let background = medianBackground(box: box, kernel: Int(lh * 2.2) | 1)
    var d = [Float](repeating: 0, count: w * h)
    var lo = Float.greatestFiniteMagnitude, hi: Float = 0
    for i in d.indices {
      d[i] = Colour.distance(lab[i], background[i])
      lo = min(lo, d[i])
      hi = max(hi, d[i])
    }
    let span = max(hi - lo, 1e-3)
    var levels = [UInt8](repeating: 0, count: w * h)
    var histogram = [Int](repeating: 0, count: 256)
    for i in d.indices {
      let level = UInt8(min(255, max(0, ((d[i] - lo) / span * 255).rounded())))
      levels[i] = level
      histogram[Int(level)] += 1
    }
    let t = otsu(histogram, total: w * h)
    var core = Mask(w: w, h: h), weak = Mask(w: w, h: h)
    for i in levels.indices {
      if Double(levels[i]) > Double(t) { core.v[i] = 1 }
      if Double(levels[i]) > Double(t) * 0.45 { weak.v[i] = 1 }
    }
    // Weak pixels joined to a core pixel (8-connected).
    var mask = Mask(w: w, h: h)
    var stack = [Int]()
    for i in core.v.indices where core.v[i] == 1 {
      mask.v[i] = 1
      stack.append(i)
    }
    while let i = stack.popLast() {
      let x = i % w, y = i / w
      for dy in -1...1 {
        for dx in -1...1 {
          let nx = x + dx, ny = y + dy
          guard nx >= 0, ny >= 0, nx < w, ny < h else { continue }
          let j = ny * w + nx
          if weak.v[j] == 1 && mask.v[j] == 0 {
            mask.v[j] = 1
            stack.append(j)
          }
        }
      }
    }
    // Rims are a few pixels, whatever the letter size.
    let s = min(9, max(3, Int(lh * 0.25))) | 1
    mask = mask & core.dilated(s)
    var strokes = [Lab]()
    for i in core.v.indices where core.v[i] == 1 { strokes.append(lab[i]) }
    if strokes.count > 50 {
      let (centres, _) = kmeans2(strokes)
      let nearCore = core.dilated(s * 2 + 1)
      for i in lab.indices where nearCore.v[i] == 1 && mask.v[i] == 0 {
        if min(Colour.distance(lab[i], centres.0), Colour.distance(lab[i], centres.1)) < 22 {
          mask.v[i] = 1
        }
      }
    }
    return mask
  }

  /// A per-channel median filter of [kernel] over the crop, computed on a
  /// smaller copy (kernel at most 15 there) and scaled back.
  private func medianBackground(box: Box, kernel: Int) -> [Lab] {
    let w = box.w, h = box.h
    let k = max(5, min(kernel, (min(w, h) - 1) | 1))
    let f = min(1, 15 / Double(k))
    let sw = max(1, Int(Double(w) * f)), sh = max(1, Int(Double(h) * f))
    // Area average down to sw × sh.
    var small = [[Float]](repeating: [Float](repeating: 0, count: sw * sh), count: 3)
    for sy in 0..<sh {
      let ya = sy * h / sh, yb = max(ya + 1, (sy + 1) * h / sh)
      for sx in 0..<sw {
        let xa = sx * w / sw, xb = max(xa + 1, (sx + 1) * w / sw)
        var r = 0, g = 0, b = 0
        for y in ya..<yb {
          for x in xa..<xb {
            let c = page.rgb(box.x0 + x, box.y0 + y)
            r += c.0; g += c.1; b += c.2
          }
        }
        let n = Float((yb - ya) * (xb - xa))
        small[0][sy * sw + sx] = Float(r) / n
        small[1][sy * sw + sx] = Float(g) / n
        small[2][sy * sw + sx] = Float(b) / n
      }
    }
    let sk = max(3, Int((Double(k) * f).rounded()) | 1)
    let r = sk / 2
    var filtered = small
    var counts = [Int](repeating: 0, count: 256)
    for c in 0..<3 {
      for y in 0..<sh {
        for x in 0..<sw {
          for i in 0..<256 { counts[i] = 0 }
          var n = 0
          for yy in max(0, y - r)...min(sh - 1, y + r) {
            for xx in max(0, x - r)...min(sw - 1, x + r) {
              counts[Int(small[c][yy * sw + xx])] += 1
              n += 1
            }
          }
          var seen = 0, value = 0
          while value < 255 {
            seen += counts[value]
            if seen * 2 > n { break }
            value += 1
          }
          filtered[c][y * sw + x] = Float(value)
        }
      }
    }
    // Bilinear back to w × h, as Lab.
    var out = [Lab](repeating: .zero, count: w * h)
    for y in 0..<h {
      let fy = max(0, min(Float(sh - 1), (Float(y) + 0.5) * Float(sh) / Float(h) - 0.5))
      let y0 = Int(fy), y1 = min(sh - 1, y0 + 1), ty = fy - Float(y0)
      for x in 0..<w {
        let fx = max(0, min(Float(sw - 1), (Float(x) + 0.5) * Float(sw) / Float(w) - 0.5))
        let x0 = Int(fx), x1 = min(sw - 1, x0 + 1), tx = fx - Float(x0)
        func at(_ c: Int) -> Int {
          let a = filtered[c][y0 * sw + x0] * (1 - tx) + filtered[c][y0 * sw + x1] * tx
          let b = filtered[c][y1 * sw + x0] * (1 - tx) + filtered[c][y1 * sw + x1] * tx
          return Int((a * (1 - ty) + b * ty).rounded())
        }
        out[y * w + x] = Colour.lab(at(0), at(1), at(2))
      }
    }
    return out
  }

  private func otsu(_ histogram: [Int], total: Int) -> Int {
    var sum = 0.0
    for i in 0..<256 { sum += Double(i * histogram[i]) }
    var sumB = 0.0, wB = 0.0, best = 0.0, threshold = 0
    for i in 0..<256 {
      wB += Double(histogram[i])
      if wB == 0 { continue }
      let wF = Double(total) - wB
      if wF == 0 { break }
      sumB += Double(i * histogram[i])
      let mB = sumB / wB, mF = (sum - sumB) / wF
      let between = wB * wF * (mB - mF) * (mB - mF)
      if between > best {
        best = between
        threshold = i
      }
    }
    return threshold
  }

  /// Two colour groups: their centres and each sample's group.
  private func kmeans2(_ samples: [Lab]) -> ((Lab, Lab), [Int]) {
    let step = max(1, samples.count / 20_000)
    let pool = stride(from: 0, to: samples.count, by: step).map { samples[$0] }
    let mean = pool.reduce(Lab.zero, +) / Float(pool.count)
    var a = pool.max { Colour.distance($0, mean) < Colour.distance($1, mean) } ?? mean
    var b = pool.max { Colour.distance($0, a) < Colour.distance($1, a) } ?? mean
    for _ in 0..<10 {
      var sa = Lab.zero, sb = Lab.zero, na: Float = 0, nb: Float = 0
      for p in pool {
        if Colour.distance(p, a) <= Colour.distance(p, b) {
          sa += p; na += 1
        } else {
          sb += p; nb += 1
        }
      }
      if na > 0 { a = sa / na }
      if nb > 0 { b = sb / nb }
    }
    let labels = samples.map { Colour.distance($0, a) <= Colour.distance($0, b) ? 0 : 1 }
    return ((a, b), labels)
  }

  /// The letters' stroke width as a share of their height: the middle run
  /// of ink across a row, mostly the upright strokes. Over art an ink pixel
  /// is nearer the ink than the outline too. Nil with too little ink to say.
  private func strokeWeight(_ lab: [Lab], mask: Mask, work: Work, paper: Lab) -> Double? {
    func labOf(_ argb: Int) -> Lab { Colour.lab((argb >> 16) & 0xFF, (argb >> 8) & 0xFF, argb & 0xFF) }
    let ink = labOf(work.ink), rim = labOf(work.rim)
    var runs = [Int]()
    for y in 0..<mask.h {
      var run = 0
      for x in 0...mask.w {
        var on = false
        if x < mask.w {
          let i = y * mask.w + x
          if mask.v[i] == 1 {
            let d = Colour.distance(lab[i], ink)
            on = d < Colour.distance(lab[i], paper) && (work.flat || d < Colour.distance(lab[i], rim))
          }
        }
        if on {
          run += 1
        } else if run > 0 {
          runs.append(run)
          run = 0
        }
      }
    }
    guard runs.count >= 20, work.lh > 0 else { return nil }
    runs.sort()
    return Double(runs[runs.count / 2]) / work.lh
  }

  /// The middle length of the runs of [mask] across its rows: mostly the
  /// upright strokes' width. Nil with too few to say.
  private func middleRun(_ mask: Mask) -> Int? {
    var runs = [Int]()
    for y in 0..<mask.h {
      var run = 0
      for x in 0...mask.w {
        if x < mask.w && mask.v[y * mask.w + x] == 1 {
          run += 1
        } else if run > 0 {
          runs.append(run)
          run = 0
        }
      }
    }
    guard runs.count >= 20 else { return nil }
    runs.sort()
    return runs[runs.count / 2]
  }

  /// The letters' colour and their outline's (or the second shade).
  private func inkAndRim(_ lab: [Lab], mask: Mask, box: Box, paper: Lab) -> (Int, Int) {
    var samples = [Lab](), where_ = [Int]()
    for i in mask.v.indices where mask.v[i] == 1 {
      samples.append(lab[i])
      where_.append(i)
    }
    guard samples.count > 30 else { return (0xFF14_1414, 0xFFFF_FFFF) }
    let (centres, labels) = kmeans2(samples)
    var sums = [[Float]](repeating: [0, 0, 0], count: 2), counts = [0, 0]
    for (n, i) in where_.enumerated() {
      let (r, g, b) = page.rgb(box.x0 + i % box.w, box.y0 + i / box.w)
      let l = labels[n]
      sums[l][0] += Float(r); sums[l][1] += Float(g); sums[l][2] += Float(b)
      counts[l] += 1
    }
    // The ink is the group farthest from the paper, if it is not a sliver.
    func score(_ l: Int) -> Float {
      let share = Float(counts[l]) / Float(samples.count)
      return share > 0.15 ? Colour.distance(l == 0 ? centres.0 : centres.1, paper) : -1
    }
    let ink = score(0) >= score(1) ? 0 : 1
    func colour(_ l: Int) -> Int {
      let n = Float(max(1, counts[l]))
      return Colour.argb(sums[l][0] / n, sums[l][1] / n, sums[l][2] / n)
    }
    return (colour(ink), colour(1 - ink))
  }

  // MARK: Redraw art with MI-GAN

  private func gutterRow(_ y: Int) -> Bool { uniform(count: page.width) { page.gray($0, y) } }

  private func gutterColumn(_ x: Int, _ y0: Int, _ y1: Int) -> Bool {
    uniform(count: y1 - y0) { page.gray(x, y0 + $0) }
  }

  /// Whether 98.5% of the values are within 12 of their median.
  private func uniform(count: Int, _ value: (Int) -> Int) -> Bool {
    guard count > 0 else { return true }
    var histogram = [Int](repeating: 0, count: 256)
    var values = [Int](repeating: 0, count: count)
    for i in 0..<count {
      values[i] = value(i)
      histogram[values[i]] += 1
    }
    var seen = 0, median = 0
    while median < 255 {
      seen += histogram[median]
      if seen * 2 > count { break }
      median += 1
    }
    var near = 0
    for v in values where abs(v - median) < 12 { near += 1 }
    return Double(near) > Double(count) * 0.985
  }

  /// The panel holding [box]: out to the first all-paper row or column (the
  /// gutter), so the model never borrows art from the next panel.
  private func panel(of box: Box) -> Box {
    var top = box.y0
    while top > 0 && !gutterRows[top - 1] { top -= 1 }
    var bottom = box.y1
    while bottom < page.height && !gutterRows[bottom] { bottom += 1 }
    var left = box.x0
    while left > 0 && !gutterColumn(left - 1, top, bottom) { left -= 1 }
    var right = box.x1
    while right < page.width && !gutterColumn(right, top, bottom) { right += 1 }
    return Box(x0: left, y0: top, x1: right, y1: bottom)
  }

  private func inpaint(_ work: Work, mask: inout [UInt8], model: MLModel, windows: Int) -> Int {
    var windows = windows
    guard let first = work.art.first else { return windows }
    // Everything to redraw, even letters that run past the panel's edge
    // (a column of white paper there passes for a gutter).
    var area = Box(x0: first % page.width, y0: first / page.width, x1: 0, y1: 0)
    for i in work.art {
      let x = i % page.width, y = i / page.width
      area.x0 = min(area.x0, x); area.x1 = max(area.x1, x + 1)
      area.y0 = min(area.y0, y); area.y1 = max(area.y1, y + 1)
    }
    let p = panel(of: area)
    let s = Self.window, pad = Self.pad
    for ty in stride(from: area.y0, to: max(area.y0 + 1, area.y1), by: s - 2 * pad) {
      for tx in stride(from: area.x0, to: max(area.x0 + 1, area.x1), by: s - 2 * pad) {
        if windows >= maxWindows { return windows }
        let y0 = max(p.y0, min(ty - pad, p.y1 - s)), x0 = max(p.x0, min(tx - pad, p.x1 - s))
        let window = Box(x0: x0, y0: y0, x1: min(p.x1, x0 + s), y1: min(p.y1, y0 + s))
        if window.isEmpty { continue }
        var any = false
        for y in window.y0..<window.y1 where !any {
          for x in window.x0..<window.x1 where mask[y * page.width + x] == 1 {
            any = true
            break
          }
        }
        if !any { continue }
        guard redraw(window, mask: &mask, model: model) else { return windows }
        windows += 1
      }
    }
    return windows
  }

  /// Runs MI-GAN on [window] (scaled to 512 when smaller) and copies the
  /// redrawn pixels under [mask] back into the page.
  private func redraw(_ window: Box, mask: inout [UInt8], model: MLModel) -> Bool {
    let s = Self.window
    let plane = s * s
    guard let image = try? MLMultiArray(shape: [1, 3, NSNumber(value: s), NSNumber(value: s)], dataType: .float32),
          let hole = try? MLMultiArray(shape: [1, 1, NSNumber(value: s), NSNumber(value: s)], dataType: .float32)
    else { return false }
    let ip = image.dataPointer.bindMemory(to: Float.self, capacity: plane * 3)
    let hp = hole.dataPointer.bindMemory(to: Float.self, capacity: plane)
    let sx = Double(window.w) / Double(s), sy = Double(window.h) / Double(s)
    for y in 0..<s {
      let py = window.y0 + min(window.h - 1, Int(Double(y) * sy))
      for x in 0..<s {
        let px = window.x0 + min(window.w - 1, Int(Double(x) * sx))
        let (r, g, b) = page.rgb(px, py)
        let i = y * s + x
        ip[i] = Float(r)
        ip[plane + i] = Float(g)
        ip[plane * 2 + i] = Float(b)
        hp[i] = mask[py * page.width + px] == 1 ? 0 : 255
      }
    }
    guard let features = try? MLDictionaryFeatureProvider(dictionary: [
      "image": MLFeatureValue(multiArray: image), "mask": MLFeatureValue(multiArray: hole),
    ]),
      let output = try? model.prediction(from: features),
      let result = output.featureValue(for: "result")?.multiArrayValue
    else { return false }
    let strides = result.strides.map(\.intValue)
    guard strides.count == 4 else { return false }
    let read: (Int, Int, Int) -> Float
    switch result.dataType {
    case .float32:
      let rp = result.dataPointer.bindMemory(to: Float.self, capacity: result.count)
      read = { c, y, x in rp[c * strides[1] + y * strides[2] + x * strides[3]] }
    case .double:
      let rp = result.dataPointer.bindMemory(to: Double.self, capacity: result.count)
      read = { c, y, x in Float(rp[c * strides[1] + y * strides[2] + x * strides[3]]) }
    default:
      read = { c, y, x in result[[0, NSNumber(value: c), NSNumber(value: y), NSNumber(value: x)]].floatValue }
    }
    func clamp(_ v: Float) -> UInt8 { UInt8(max(0, min(255, v.rounded()))) }
    for y in window.y0..<window.y1 {
      for x in window.x0..<window.x1 where mask[y * page.width + x] == 1 {
        // Bilinear from the 512 result back to the window's pixels.
        let fx = max(0, min(Double(s - 1), (Double(x - window.x0) + 0.5) / sx - 0.5))
        let fy = max(0, min(Double(s - 1), (Double(y - window.y0) + 0.5) / sy - 0.5))
        let x0 = Int(fx), y0 = Int(fy), x1 = min(s - 1, x0 + 1), y1 = min(s - 1, y0 + 1)
        let tx = Float(fx - Double(x0)), ty = Float(fy - Double(y0))
        var c = [Float](repeating: 0, count: 3)
        for ch in 0..<3 {
          let a = read(ch, y0, x0) * (1 - tx) + read(ch, y0, x1) * tx
          let b = read(ch, y1, x0) * (1 - tx) + read(ch, y1, x1) * tx
          c[ch] = a * (1 - ty) + b * ty
        }
        if gray {
          let l = c[0] * 0.299 + c[1] * 0.587 + c[2] * 0.114
          c = [l, l, l]
        }
        let p = (y * page.width + x) * 4
        page.px[p] = clamp(c[0])
        page.px[p + 1] = clamp(c[1])
        page.px[p + 2] = clamp(c[2])
        mask[y * page.width + x] = 0
      }
    }
    return true
  }

  // MARK: Patches

  /// Writes the cleaned parts of the page as PNG files, overlapping parts
  /// joined. Rects are normalized to the page.
  private func writePatches(_ boxes: [Box], to directory: URL) -> [[String: Any]] {
    var joined = [Box]()
    for box in boxes {
      var merged = box
      var changed = true
      while changed {
        changed = false
        if let i = joined.firstIndex(where: { $0.intersects(merged) }) {
          merged = merged.union(joined.remove(at: i))
          changed = true
        }
      }
      joined.append(merged)
    }
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    var out = [[String: Any]]()
    for (n, box) in joined.enumerated() {
      let name = "patch-\(n).png"
      guard writePNG(box, to: directory.appendingPathComponent(name)) else { continue }
      out.append([
        "r": [
          Double(box.x0) / Double(page.width), Double(box.y0) / Double(page.height),
          Double(box.w) / Double(page.width), Double(box.h) / Double(page.height),
        ],
        "file": name,
      ])
    }
    return out
  }

  private func writePNG(_ box: Box, to url: URL) -> Bool {
    var bytes = [UInt8](repeating: 255, count: box.w * box.h * 4)
    for y in 0..<box.h {
      for x in 0..<box.w {
        let s = ((box.y0 + y) * page.width + box.x0 + x) * 4
        let d = (y * box.w + x) * 4
        bytes[d] = page.px[s]
        bytes[d + 1] = page.px[s + 1]
        bytes[d + 2] = page.px[s + 2]
      }
    }
    guard let provider = CGDataProvider(data: Data(bytes) as CFData),
          let image = CGImage(
            width: box.w, height: box.h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: box.w * 4,
            space: PageImage.sRGB,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
          ),
          let destination = CGImageDestinationCreateWithURL(
            url as CFURL, UTType.png.identifier as CFString, 1, nil
          )
    else { return false }
    CGImageDestinationAddImage(destination, image, nil)
    return CGImageDestinationFinalize(destination)
  }
}
