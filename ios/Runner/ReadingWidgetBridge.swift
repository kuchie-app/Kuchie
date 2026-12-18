// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import Flutter
import UIKit
import WidgetKit

/// Hands the Continue reading widget its rows and covers.
enum ReadingWidgetBridge {
  /// Kept while an update is on its way, so going to the background does
  /// not suspend Kuchie halfway through it.
  @MainActor private static var backgroundTask = UIBackgroundTaskIdentifier.invalid

  @MainActor
  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "kuchie/reading_widget", binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      MainActor.assumeIsolated {
        switch call.method {
        case "placedFamilies":
          placedFamilies { families in
            if !families.isEmpty { beginBackgroundTask() }
            result(families)
          }
        case "update":
          guard let args = call.arguments as? [String: Any],
            let json = args["json"] as? String
          else {
            endBackgroundTask()
            result(FlutterError(
              code: "invalid_reading_widget", message: "Expected the widget's rows", details: nil
            ))
            return
          }
          let covers = (args["covers"] as? [String: FlutterStandardTypedData] ?? [:])
            .mapValues(\.data)
          DispatchQueue.global(qos: .utility).async {
            let saved = ReadingWidgetStore.save(json: Data(json.utf8), covers: covers)
            if saved { WidgetCenter.shared.reloadTimelines(ofKind: ReadingWidgetStore.kind) }
            Task { @MainActor in
              endBackgroundTask()
              result(saved)
            }
          }
        case "done":
          endBackgroundTask()
          result(nil)
        default:
          result(FlutterMethodNotImplemented)
        }
      }
    }
  }

  /// The sizes of the Continue reading widgets placed ("systemLarge"…);
  /// empty without one, so Kuchie does no widget work for anyone without
  /// one, and covers for six rows are only made for a large one.
  @MainActor
  private static func placedFamilies(_ done: @escaping @MainActor ([String]) -> Void) {
    guard ReadingWidgetStore.directory != nil else {
      done([])
      return
    }
    WidgetCenter.shared.getCurrentConfigurations { configurations in
      let families = Set(
        ((try? configurations.get()) ?? [])
          .filter { $0.kind == ReadingWidgetStore.kind }
          .map { name($0.family) })
      Task { @MainActor in done(Array(families)) }
    }
  }

  private static func name(_ family: WidgetFamily) -> String {
    switch family {
    case .systemSmall: "systemSmall"
    case .systemMedium: "systemMedium"
    case .systemLarge: "systemLarge"
    // Lock Screen sizes are iOS 16 cases; the app still runs on iOS 15.
    default: "other"
    }
  }

  @MainActor
  private static func beginBackgroundTask() {
    guard backgroundTask == .invalid else { return }
    backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "ReadingWidget") {
      // The expiration handler runs on the main thread.
      MainActor.assumeIsolated { endBackgroundTask() }
    }
  }

  @MainActor
  private static func endBackgroundTask() {
    guard backgroundTask != .invalid else { return }
    UIApplication.shared.endBackgroundTask(backgroundTask)
    backgroundTask = .invalid
  }
}
