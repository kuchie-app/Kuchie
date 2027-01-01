import CoreGraphics
import Flutter
import ImageIO
import PDFKit
import UniformTypeIdentifiers

/// What importing files needs from the system: the pages of a PDF as
/// pictures, and text in encodings from before UTF-8.
final class FilesBridge: NSObject, FlutterPlugin {
  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "kuchie/files", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(FilesBridge(), channel: channel)
  }

  // PDFs are drawn one page at a time, so a weak device never holds two.
  private let pdfQueue = DispatchQueue(label: "kuchie.pdf", qos: .userInitiated)
  private var open: (path: String, password: String?, document: PDFDocument)?
  private var closing: DispatchWorkItem?

  private enum Failure: String, Error {
    case password, damaged, drm
    case storage = "storageFull"
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let arguments = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "pdfPageCount":
      answer(on: pdfQueue, result) { try self.document(arguments).pageCount }
    case "drawPdfPage":
      answer(on: pdfQueue, result) { try self.draw(arguments) }
    case "decodeText":
      guard let bytes = arguments["bytes"] as? FlutterStandardTypedData,
            let charset = arguments["charset"] as? String
      else {
        result(FlutterMethodNotImplemented)
        return
      }
      answer(on: .global(qos: .userInitiated), result) {
        let encoding = CFStringConvertIANACharSetNameToEncoding(charset as CFString)
        guard encoding != kCFStringEncodingInvalidId else { return nil }
        return String(
          data: bytes.data,
          encoding: String.Encoding(
            rawValue: CFStringConvertEncodingToNSStringEncoding(encoding)))
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func answer(
    on queue: DispatchQueue, _ result: @escaping FlutterResult, _ work: @escaping () throws -> Any?
  ) {
    queue.async {
      let value: Any?
      do {
        value = try autoreleasepool(invoking: work)
      } catch {
        value = FlutterError(
          code: (error as? Failure)?.rawValue ?? "damaged",
          message: error.localizedDescription, details: nil)
      }
      DispatchQueue.main.async { result(value) }
    }
  }

  /// The document stays open while its pages are read, and closes when
  /// nothing was asked of it for a while.
  private func document(_ arguments: [String: Any]) throws -> PDFDocument {
    guard let path = arguments["path"] as? String else { throw Failure.damaged }
    let password = arguments["password"] as? String
    closing?.cancel()
    let work = DispatchWorkItem { [weak self] in self?.open = nil }
    closing = work
    pdfQueue.asyncAfter(deadline: .now() + 30, execute: work)
    if let open, open.path == path, open.password == password { return open.document }
    open = nil
    guard let document = PDFDocument(url: URL(fileURLWithPath: path)) else {
      throw Self.hasShopLock(path) ? Failure.drm : Failure.damaged
    }
    if document.isLocked && !document.unlock(withPassword: password ?? "") {
      throw Failure.password
    }
    open = (path, password, document)
    return document
  }

  /// A PDF sold with a lock of its own names the lock near its end.
  private static func hasShopLock(_ path: String) -> Bool {
    guard let file = FileHandle(forReadingAtPath: path) else { return false }
    defer { try? file.close() }
    guard let size = try? file.seekToEnd(),
          (try? file.seek(toOffset: size > 65536 ? size - 65536 : 0)) != nil,
          let tail = try? file.readToEnd()
    else { return false }
    return ["/EBX_HANDLER", "/ADEPT", "/FOPN_fLock"].contains {
      tail.range(of: Data($0.utf8)) != nil
    }
  }

  private func draw(_ arguments: [String: Any]) throws -> Bool {
    let document = try document(arguments)
    guard let index = arguments["page"] as? Int, let target = arguments["target"] as? String,
          let maxWidth = arguments["maxWidth"] as? Int, let page = document.page(at: index)
    else { throw Failure.damaged }
    let box = page.bounds(for: .cropBox)
    let turned = page.rotation % 180 != 0
    let size = CGSize(
      width: max(turned ? box.height : box.width, 1),
      height: max(turned ? box.width : box.height, 1))
    // No page takes more than 16 million pixels, however long it is.
    let scale = min(
      CGFloat(maxWidth) / size.width, sqrt(16_000_000 / (size.width * size.height)))
    let width = max(Int((size.width * scale).rounded()), 1)
    let height = max(Int((size.height * scale).rounded()), 1)
    guard let context = CGContext(
      data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
    else { throw Failure.damaged }
    context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    context.scaleBy(x: CGFloat(width) / size.width, y: CGFloat(height) / size.height)
    context.interpolationQuality = .high
    page.draw(with: .cropBox, to: context)
    guard let image = context.makeImage() else { throw Failure.damaged }
    // Written beside the target first: the reader takes a file for a page
    // as soon as it is there.
    let url = URL(fileURLWithPath: target)
    let partial = url.appendingPathExtension("part")
    guard let destination = CGImageDestinationCreateWithURL(
      partial as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
    else { throw Failure.storage }
    CGImageDestinationAddImage(
      destination, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
    guard CGImageDestinationFinalize(destination) else { throw Failure.storage }
    _ = try FileManager.default.replaceItemAt(url, withItemAt: partial)
    return true
  }
}
