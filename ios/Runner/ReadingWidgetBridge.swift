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
        case "isInUse":
          isInUse { used in
            if used { beginBackgroundTask() }
            result(used)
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

  /// True only with a Continue reading widget placed, so Kuchie does no
  /// widget work for anyone without one.
  @MainActor
  private static func isInUse(_ done: @escaping @MainActor (Bool) -> Void) {
    guard ReadingWidgetStore.directory != nil else {
      done(false)
      return
    }
    WidgetCenter.shared.getCurrentConfigurations { configurations in
      let used = (try? configurations.get())?
        .contains { $0.kind == ReadingWidgetStore.kind } ?? false
      Task { @MainActor in done(used) }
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
