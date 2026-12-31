import Flutter
import UIKit

/// Files other apps open in Kuchie or share with it, as `OpenedFiles.kt` on
/// Android. iOS may hand over the file itself instead of a copy, so each is
/// copied first; importing moves the copy into the library.
final class OpenedFiles: NSObject, FlutterPlugin, FlutterSceneLifeCycleDelegate {
  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "kuchie/opened", binaryMessenger: registrar.messenger())
    let files = OpenedFiles(channel)
    registrar.addMethodCallDelegate(files, channel: channel)
    registrar.addSceneDelegate(files)
    registrar.publish(files)
  }

  private struct Arrival {
    let url: URL
    /// The sender's own file, which stays where it is.
    let isOriginal: Bool
    let isScoped: Bool
  }

  private let channel: FlutterMethodChannel
  private let queue = DispatchQueue(label: "kuchie.opened", qos: .userInitiated)
  private var waiting: [Arrival] = []

  private init(_ channel: FlutterMethodChannel) {
    self.channel = channel
  }

  func scene(
    _ scene: UIScene, willConnectTo session: UISceneSession,
    options connectionOptions: UIScene.ConnectionOptions?
  ) -> Bool {
    receive(connectionOptions?.urlContexts ?? [])
  }

  func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) -> Bool {
    receive(URLContexts)
  }

  /// Whether [contexts] brought files, which then aren't links to follow.
  private func receive(_ contexts: Set<UIOpenURLContext>) -> Bool {
    let files = contexts.filter { $0.url.isFileURL }
    guard !files.isEmpty else { return false }
    waiting += files
      .sorted {
        $0.url.lastPathComponent.localizedStandardCompare($1.url.lastPathComponent)
          == .orderedAscending
      }
      .map {
        Arrival(
          url: $0.url, isOriginal: $0.options.openInPlace,
          isScoped: $0.url.startAccessingSecurityScopedResource())
      }
    channel.invokeMethod("arrived", arguments: nil)
    return files.count == contexts.count
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "take" else {
      result(FlutterMethodNotImplemented)
      return
    }
    let files = waiting
    waiting = []
    queue.async {
      let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("opened/\(UUID().uuidString)", isDirectory: true)
      let copies = files.enumerated().map { index, file in
        Self.collect(file, into: folder.appendingPathComponent("\(index)", isDirectory: true))
      }
      DispatchQueue.main.async { result(copies) }
    }
  }

  /// The path of the copy; one that couldn't be read stays empty, which
  /// importing then reports.
  private static func collect(_ file: Arrival, into folder: URL) -> String {
    defer { if file.isScoped { file.url.stopAccessingSecurityScopedResource() } }
    let manager = FileManager.default
    let target = folder.appendingPathComponent(file.url.lastPathComponent)
    do {
      try manager.createDirectory(at: folder, withIntermediateDirectories: true)
      if file.isOriginal {
        // Also fetches a file that is still in iCloud only.
        var refusal: NSError?
        var failure: Error?
        NSFileCoordinator().coordinate(
          readingItemAt: file.url, options: .withoutChanges, error: &refusal
        ) { url in
          do { try manager.copyItem(at: url, to: target) } catch { failure = error }
        }
        if let error = refusal ?? failure { throw error }
      } else {
        try manager.moveItem(at: file.url, to: target)
      }
    } catch {
      try? manager.removeItem(at: target)
      manager.createFile(atPath: target.path, contents: nil)
    }
    return target.path
  }
}
