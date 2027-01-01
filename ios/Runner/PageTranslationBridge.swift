import Flutter
import NaturalLanguage
import SwiftUI
import UIKit
import Vision

#if canImport(Translation)
import Translation
#endif

/// Reads the text on a reader page (Vision) and translates it on the device
/// (Apple Translation), for the reader's page translation.
///
/// `recognize` takes the page as Flutter decoded it (RGBA), so the boxes it
/// returns match what the reader shows, crops and downscaling included.
/// Boxes are normalized to the page, origin top left.
final class PageTranslationBridge {
  private static let channelName = "kuchie/page_translation"

  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: channelName, binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "capabilities":
        result(capabilities())
      case "recognize":
        recognize(call.arguments as? [String: Any], result: result)
      case "recognizeFile":
        recognizeFile(call.arguments as? [String: Any], result: result)
      case "languageStatus":
        languageStatus(call.arguments as? [String: Any], result: result)
      case "translate":
        translate(call.arguments as? [String: Any], result: result)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private static func capabilities() -> [String: Any] {
    var ocr = "none"
    if #available(iOS 26.0, *) {
      ocr = "documents"
    } else if #available(iOS 18.0, *) {
      ocr = "text"
    } else if #available(iOS 16.0, *) {
      ocr = "legacy"
    }
    var translate = false
    #if canImport(Translation)
    if #available(iOS 18.0, *) { translate = true }
    #endif
    return ["ocr": ocr, "translate": translate]
  }

  // MARK: Text recognition

  private struct Block {
    var text: String
    /// Pixels in the whole page, origin top left.
    var rect: CGRect
    /// Which slice of a long strip read it; Dart joins a bubble two slices
    /// read in part. Nil when the page was read whole.
    var slice: Int? = nil
    /// The words' own boxes, in the same space as [rect]: clean translation
    /// erases around these, not the paragraph's whole box, so art behind
    /// the text stays. Empty when the reader gives none.
    var letters: [CGRect] = []
  }

  private static func recognize(_ arguments: [String: Any]?, result: @escaping FlutterResult) {
    guard let arguments,
          let data = (arguments["rgba"] as? FlutterStandardTypedData)?.data,
          let width = arguments["width"] as? Int,
          let height = arguments["height"] as? Int,
          width > 0, height > 0, data.count >= width * height * 4,
          let image = makeImage(data, width: width, height: height)
    else {
      result(FlutterError(code: "bad_image", message: nil, details: nil))
      return
    }
    respond(recognizing: image, result: result)
  }

  /// A page drawn in strips (taller than a texture) is read from its file.
  private static func recognizeFile(_ arguments: [String: Any]?, result: @escaping FlutterResult) {
    guard let path = arguments?["path"] as? String else {
      result(FlutterError(code: "bad_image", message: nil, details: nil))
      return
    }
    Task.detached(priority: .utility) {
      guard let image = pageImage(path) else {
        await MainActor.run {
          result(FlutterError(code: "bad_image", message: nil, details: nil))
        }
        return
      }
      await MainActor.run { respond(recognizing: image, result: result) }
    }
  }

  /// The page at its own size. On a device with 2 or 3 GB a very long one is
  /// read smaller: at 1600 x 50000 its pixels alone would take 320 MB.
  private static func pageImage(_ path: String) -> CGImage? {
    guard let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: path) as CFURL, nil)
    else { return nil }
    let most = 32_000_000.0
    if ProcessInfo.processInfo.physicalMemory < 3_500_000_000,
       let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
       let width = properties[kCGImagePropertyPixelWidth] as? Double,
       let height = properties[kCGImagePropertyPixelHeight] as? Double, width * height > most
    {
      return CGImageSourceCreateThumbnailAtIndex(source, 0, [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceThumbnailMaxPixelSize:
          Int(max(width, height) * (most / (width * height)).squareRoot()),
      ] as CFDictionary)
    }
    return CGImageSourceCreateImageAtIndex(source, 0, nil)
  }

  private static func respond(recognizing image: CGImage, result: @escaping FlutterResult) {
    let width = image.width
    let height = image.height
    guard #available(iOS 16.0, *) else {
      result(FlutterError(code: "ocr_unavailable", message: nil, details: nil))
      return
    }
    Task.detached(priority: .utility) {
      do {
        let blocks = try await recognizeTiles(image)
        let page = blocks.map(\.text).joined(separator: "\n")
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(page)
        let payload: [String: Any] = [
          "language": recognizer.dominantLanguage?.rawValue ?? NSNull(),
          "blocks": blocks.map { block -> [String: Any] in
            var item: [String: Any] = [
              "text": block.text,
              "x": Double(block.rect.minX) / Double(width),
              "y": Double(block.rect.minY) / Double(height),
              "w": Double(block.rect.width) / Double(width),
              "h": Double(block.rect.height) / Double(height),
            ]
            if let slice = block.slice { item["slice"] = slice }
            if !block.letters.isEmpty {
              item["g"] = block.letters.map { r -> [Double] in
                [
                  Double(r.minX) / Double(width), Double(r.minY) / Double(height),
                  Double(r.width) / Double(width), Double(r.height) / Double(height),
                ]
              }
            }
            return item
          },
          "paragraphs": paragraphsAvailable,
          "width": width,
          "height": height,
        ]
        await MainActor.run { result(payload) }
      } catch {
        await MainActor.run {
          result(FlutterError(code: "ocr_failed", message: "\(error)", details: nil))
        }
      }
    }
  }

  /// iOS 26 returns whole paragraphs (one per speech bubble); earlier
  /// versions return lines, which Dart groups into bubbles.
  private static var paragraphsAvailable: Bool {
    if #available(iOS 26.0, *) { return true }
    return false
  }

  private static func makeImage(_ data: Data, width: Int, height: Int) -> CGImage? {
    guard let provider = CGDataProvider(data: data as CFData) else { return nil }
    return CGImage(
      width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
      bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
      provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
  }

  /// Long strips (webtoons) are read in overlapping slices: Vision scales a
  /// whole strip down until its text is too small to read. A block belongs
  /// to the slice that holds its centre outside the overlap, so a bubble on
  /// a seam is read once; one that slices read in part, Dart joins.
  @available(iOS 16.0, *)
  private static func recognizeTiles(_ image: CGImage) async throws -> [Block] {
    let width = image.width
    let height = image.height
    let tileHeight = max(width * 3 / 2, 1)
    if height <= tileHeight * 4 / 3 {
      return try await recognizeTile(image).map { block in
        var block = block
        block.rect = denormalize(block.rect, width: width, height: height, top: 0)
        block.letters = block.letters.map {
          denormalize($0, width: width, height: height, top: 0)
        }
        return block
      }
    }
    let overlap = width / 2
    var blocks: [Block] = []
    var top = 0
    var slice = 0
    while top < height {
      try Task.checkCancellation()
      let bottom = min(top + tileHeight, height)
      guard let tile = image.cropping(to: CGRect(x: 0, y: top, width: width, height: bottom - top))
      else { break }
      let coreTop = top == 0 ? 0 : top + overlap / 2
      let coreBottom = bottom == height ? height : bottom - overlap / 2
      for var block in try await recognizeTile(tile) {
        block.rect = denormalize(block.rect, width: width, height: bottom - top, top: top)
        block.letters = block.letters.map {
          denormalize($0, width: width, height: bottom - top, top: top)
        }
        block.slice = slice
        let center = Int(block.rect.midY)
        if center >= coreTop && center < coreBottom { blocks.append(block) }
      }
      if bottom == height { break }
      top = bottom - overlap
      slice += 1
    }
    return blocks
  }

  /// [rect] is normalized with Vision's bottom-left origin.
  private static func denormalize(_ rect: CGRect, width: Int, height: Int, top: Int) -> CGRect {
    CGRect(
      x: rect.minX * CGFloat(width),
      y: CGFloat(top) + (1 - rect.maxY) * CGFloat(height),
      width: rect.width * CGFloat(width),
      height: rect.height * CGFloat(height))
  }

  /// Smallest lettering looked for, as a share of the tile's height. Vision's
  /// default (1/32) skips whole lines of manga lettering, such as the last
  /// lines of a speech bubble; 0.02 finds them and is no slower. Smaller
  /// values start to break lines into fragments.
  private static let minimumTextHeight: Float = 0.02

  /// Boxes stay normalized (bottom-left origin) to the tile.
  @available(iOS 16.0, *)
  private static func recognizeTile(_ image: CGImage) async throws -> [Block] {
    if #available(iOS 26.0, *) {
      var documentRequest = RecognizeDocumentsRequest()
      documentRequest.textRecognitionOptions.minimumTextHeightFraction = minimumTextHeight
      let documents = try await documentRequest.perform(on: image)
      return documents.flatMap { observation in
        observation.document.paragraphs.compactMap { paragraph -> Block? in
          let text = paragraph.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
          guard !text.isEmpty else { return nil }
          // Words where the reader splits them, else lines: both on the
          // device, read with the paragraph.
          let pieces = paragraph.words ?? paragraph.lines
          return Block(
            text: text,
            rect: paragraph.boundingRegion.boundingBox.cgRect,
            letters: pieces.map { $0.boundingBox.cgRect })
        }
      }
    }
    if #available(iOS 18.0, *) {
      var request = RecognizeTextRequest()
      request.automaticallyDetectsLanguage = true
      request.recognitionLevel = .accurate
      request.minimumTextHeightFraction = minimumTextHeight
      let observations = try await request.perform(on: image)
      return observations.compactMap { observation -> Block? in
        guard let text = observation.topCandidates(1).first?.string, !text.isEmpty else {
          return nil
        }
        return Block(text: text, rect: observation.boundingBox.cgRect)
      }
    }
    // iOS 16–17: reads horizontal text in every script it supports; vertical
    // Japanese comes back empty.
    // Asked without a completion handler: when Vision fails it both calls that
    // and throws, and answering twice ends the app.
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.automaticallyDetectsLanguage = true
    request.minimumTextHeight = minimumTextHeight
    try VNImageRequestHandler(cgImage: image).perform([request])
    return (request.results ?? []).compactMap { observation in
      guard let text = observation.topCandidates(1).first?.string, !text.isEmpty else {
        return nil
      }
      return Block(text: text, rect: observation.boundingBox)
    }
  }

  // MARK: Translation

  private static func languageStatus(_ arguments: [String: Any]?, result: @escaping FlutterResult) {
    #if canImport(Translation)
    if #available(iOS 18.0, *), let target = arguments?["target"] as? String {
      let source = (arguments?["source"] as? String).map { Locale.Language(identifier: $0) }
      Task { @MainActor in
        let availability = LanguageAvailability()
        let status: LanguageAvailability.Status
        if let source {
          status = await availability.status(
            from: source, to: Locale.Language(identifier: target))
        } else {
          status = .supported
        }
        switch status {
        case .installed: result("installed")
        case .supported: result("supported")
        case .unsupported: result("unsupported")
        @unknown default: result("unsupported")
        }
      }
      return
    }
    #endif
    result("unsupported")
  }

  private static func translate(_ arguments: [String: Any]?, result: @escaping FlutterResult) {
    #if canImport(Translation)
    if #available(iOS 18.0, *),
       let texts = arguments?["texts"] as? [String],
       let target = arguments?["target"] as? String
    {
      let source = arguments?["source"] as? String
      Task { @MainActor in
        PageTranslator.shared.submit(
          PageTranslator.Job(
            texts: texts,
            source: source.map { Locale.Language(identifier: $0) },
            target: Locale.Language(identifier: target),
            reply: { outcome in
              switch outcome {
              case .success(let translated): result(translated)
              case .failure(let error):
                // A page that could not reach Apple Translation this time
                // may ask again; any other failure stops its language pair.
                let code = PageTranslator.isTransient(error) ? "translate_retry" : "translate_failed"
                result(FlutterError(code: code, message: "\(error)", details: nil))
              }
            }))
      }
      return
    }
    #endif
    result(FlutterError(code: "translate_unavailable", message: nil, details: nil))
  }
}

#if canImport(Translation)
/// Apple Translation hands out sessions only to a SwiftUI view, so a 1-point
/// invisible view sits in the window and serves the queued pages one by one.
/// The same view presents the system prompt to download a language.
@available(iOS 18.0, *)
@MainActor
final class PageTranslator: ObservableObject {
  static let shared = PageTranslator()

  struct Job {
    let texts: [String]
    let source: Locale.Language?
    let target: Locale.Language
    let reply: (Result<[String], Error>) -> Void
  }

  // Stored as Any: a class whose stored property has an iOS 18-only type
  // crashes the app at launch on iOS 16 and 17, when the runtime lists every
  // class (seen on the iPad iOS 16.4 simulator), even if never used there.
  @Published private var storedConfiguration: Any?
  var configuration: TranslationSession.Configuration? {
    get { storedConfiguration as? TranslationSession.Configuration }
    set { storedConfiguration = newValue }
  }
  private var queue: [Job] = []
  /// A session was asked for and the queue waits for it.
  private var serving = false
  /// The `.translationTask` action is running.
  private var sessionActive = false
  /// Counts session requests, so a late check for an old one does nothing.
  private var sessionRequests = 0
  private var host: UIViewController?
  /// Names the current host view, so an old one leaving does nothing.
  private var hostGeneration = 0

  func submit(_ job: Job) {
    queue.append(job)
    attachHost()
    kick()
  }

  private func kick() {
    guard !serving, let next = queue.first else { return }
    guard host?.view.window != nil else {
      // No window to present in yet (app starting or in the background).
      failQueue(TranslatorError.noWindow)
      return
    }
    serving = true
    sessionRequests += 1
    let request = sessionRequests
    if configuration?.source == next.source && configuration?.target == next.target {
      configuration?.invalidate()
    } else {
      configuration = TranslationSession.Configuration(source: next.source, target: next.target)
    }
    // SwiftUI starts the action at once; if it never does (the host view
    // left the window), the queue would otherwise wait for Dart's timeout
    // and every later page behind it. A host still in the window gets more
    // time, so a slow start is not taken for a stuck one.
    Task { @MainActor [weak self] in
      for _ in 0..<4 {
        try? await Task.sleep(for: .seconds(15))
        guard let self, self.serving, !self.sessionActive, request == self.sessionRequests else {
          return
        }
        if self.host?.view.window == nil { break }
      }
      guard let self, self.serving, !self.sessionActive, request == self.sessionRequests else {
        return
      }
      NSLog("PageTranslator: the translation session never started")
      self.failQueue(TranslatorError.notStarted)
    }
  }

  /// The host view left the window. A running session ends by itself (its
  /// task is cancelled); a session not started yet never will.
  func hostDisappeared(_ generation: Int) {
    guard generation == hostGeneration, !sessionActive, serving else { return }
    failQueue(TranslatorError.hostGone)
  }

  private func failQueue(_ error: Error) {
    let jobs = queue
    queue.removeAll()
    serving = false
    for job in jobs { job.reply(.failure(error)) }
  }

  /// Failures that say nothing about the language pair.
  nonisolated static func isTransient(_ error: Error) -> Bool {
    if error is CancellationError { return true }
    if let error = error as? TranslatorError { return error != .timedOut }
    return false
  }

  func serve(_ session: TranslationSession) async {
    sessionActive = true
    let source = configuration?.source
    let target = configuration?.target
    while !Task.isCancelled,
          let index = queue.firstIndex(where: { $0.source == source && $0.target == target }) {
      let job = queue.remove(at: index)
      do {
        let requests = job.texts.enumerated().map { offset, text in
          TranslationSession.Request(sourceText: text, clientIdentifier: String(offset))
        }
        let responses = try await translations(session, requests, source: source, target: target)
        var translated = job.texts
        for response in responses {
          if let id = response.clientIdentifier, let offset = Int(id), offset < translated.count {
            translated[offset] = response.targetText
          }
        }
        job.reply(.success(translated))
      } catch {
        // A session cancelled with its view says nothing about the pair.
        let error = Task.isCancelled ? CancellationError() : error
        // The same pair would fail the same way (declined download,
        // unsupported pair): answer its other pages now.
        let failed = queue.filter { $0.source == source && $0.target == target }
        queue.removeAll { $0.source == source && $0.target == target }
        job.reply(.failure(error))
        for other in failed { other.reply(.failure(error)) }
      }
    }
    if Task.isCancelled {
      let left = queue.filter { $0.source == source && $0.target == target }
      queue.removeAll { $0.source == source && $0.target == target }
      for job in left { job.reply(.failure(CancellationError())) }
    }
    sessionActive = false
    serving = false
    kick()
  }

  /// The framework's call can wait forever after it fails (seen in the
  /// Simulator: "Translation isn't supported on the current device"), which
  /// would hold every later page. A pair already installed answers within
  /// seconds; otherwise the person may be looking at the download prompt.
  private func translations(
    _ session: TranslationSession,
    _ requests: [TranslationSession.Request],
    source: Locale.Language?,
    target: Locale.Language?
  ) async throws -> [TranslationSession.Response] {
    var limit: Duration = .seconds(180)
    if let source, let target,
       await LanguageAvailability().status(from: source, to: target) == .installed {
      limit = .seconds(30)
    }
    return try await withCheckedThrowingContinuation { continuation in
      let reply = OnceReply(continuation)
      let work = Task { @MainActor in
        do {
          reply.answer(.success(try await session.translations(from: requests)))
        } catch {
          reply.answer(.failure(error))
        }
      }
      Task { @MainActor in
        try? await Task.sleep(for: limit)
        guard !reply.answered else { return }
        NSLog("PageTranslator: no answer after %@, giving up", "\(limit)")
        work.cancel()
        reply.answer(.failure(TranslatorError.timedOut))
      }
    }
  }

  private func attachHost() {
    if let host, host.view.window != nil { return }
    let root = UIApplication.shared.connectedScenes
      .compactMap { ($0 as? UIWindowScene)?.windows.first(where: \.isKeyWindow) }
      .first?.rootViewController
    guard let root else { return }
    host?.view.removeFromSuperview()
    host?.removeFromParent()
    hostGeneration += 1
    let controller = UIHostingController(
      rootView: PageTranslatorHost(translator: self, generation: hostGeneration))
    controller.view.backgroundColor = .clear
    controller.view.isUserInteractionEnabled = false
    controller.view.frame = CGRect(x: 0, y: 0, width: 1, height: 1)
    root.addChild(controller)
    root.view.addSubview(controller.view)
    controller.didMove(toParent: root)
    host = controller
  }

  enum TranslatorError: Error { case noWindow, timedOut, notStarted, hostGone }
}

/// Resumes a continuation once: the translation or the timeout, whichever
/// comes first. Only used on the main actor. Generic, so no iOS 18-only type
/// is stored in a class the runtime realizes at launch on older iOS.
@MainActor
private final class OnceReply<Value> {
  private let continuation: CheckedContinuation<Value, Error>
  private(set) var answered = false

  init(_ continuation: CheckedContinuation<Value, Error>) {
    self.continuation = continuation
  }

  func answer(_ outcome: Result<Value, Error>) {
    guard !answered else { return }
    answered = true
    continuation.resume(with: outcome)
  }
}

@available(iOS 18.0, *)
private struct PageTranslatorHost: View {
  @ObservedObject var translator: PageTranslator
  let generation: Int

  var body: some View {
    Color.clear
      .frame(width: 1, height: 1)
      .translationTask(translator.configuration) { session in
        await translator.serve(session)
      }
      .onDisappear { translator.hostDisappeared(generation) }
  }
}
#endif
