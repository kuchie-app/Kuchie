// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import Foundation

/// What the Continue reading widget shows, written by the app and read by
/// the widget, through the app group both share.
struct ReadingWidgetData: Codable {
  struct Labels: Codable {
    var title: String
    var description: String
    var empty: String
    var locked: String
    /// "Next chapter"; missing in rows written by Kuchie 2.5.
    var next: String?
  }

  struct Item: Codable, Identifiable {
    var id: Int
    var title: String
    var chapter: String
    var progress: Double
    var newChapters: String?
    var link: String
    /// The chapter's number alone, for the round Lock Screen widget.
    var number: String?
    /// Finished, with a newer chapter waiting: a tap opens that one.
    var next: Bool?
  }

  var locked: Bool
  /// "shelf" (covers side by side) or "list", for the medium and large
  /// widgets; set in Kuchie's Appearance settings.
  var style: String?
  var labels: Labels
  var items: [Item]

  var shelf: Bool { style != "list" }
}

enum ReadingWidgetStore {
  static let kind = "KuchieContinueReading"
  static let defaultGroup = "group.app.kuchie.reader"

  /// The app group as signed. AltStore and SideStore rename groups for the
  /// signing team and list the new names under ALTAppGroups, in the app's
  /// Info.plist and in each extension's.
  static var groupID: String {
    let parentInfo = Bundle.main.bundleURL
      .deletingLastPathComponent()  // PlugIns
      .deletingLastPathComponent()  // Kuchie.app
      .appendingPathComponent("Info.plist")
    let candidates = [
      Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String],
      (NSDictionary(contentsOf: parentInfo)?["ALTAppGroups"]) as? [String],
    ]
    for groups in candidates.compactMap({ $0 }) where !groups.isEmpty {
      return groups.first { $0.hasPrefix(defaultGroup) } ?? groups[0]
    }
    return defaultGroup
  }

  /// Nil when the build is signed without the app group: the widget then
  /// stays on its placeholder.
  static var directory: URL? {
    FileManager.default
      .containerURL(forSecurityApplicationGroupIdentifier: groupID)?
      .appendingPathComponent("ReadingWidget", isDirectory: true)
  }

  private static var dataURL: URL? { directory?.appendingPathComponent("data.json") }

  static func coverURL(_ id: Int) -> URL? {
    directory?.appendingPathComponent("covers/\(id).png")
  }

  static func load() -> ReadingWidgetData? {
    guard let url = dataURL, let data = try? Data(contentsOf: url) else { return nil }
    return try? JSONDecoder().decode(ReadingWidgetData.self, from: data)
  }

  /// Covers first, then the rows that point at them, so the widget never
  /// reads a row whose cover is still missing.
  @discardableResult
  static func save(json: Data, covers: [String: Data]) -> Bool {
    guard let directory, let dataURL,
      (try? JSONDecoder().decode(ReadingWidgetData.self, from: json)) != nil
    else { return false }
    let coverDirectory = directory.appendingPathComponent("covers", isDirectory: true)
    let files = FileManager.default
    do {
      try files.createDirectory(at: coverDirectory, withIntermediateDirectories: true)
      for (id, bytes) in covers {
        try bytes.write(to: coverDirectory.appendingPathComponent("\(id).png"), options: .atomic)
      }
      // Covers of series no longer shown.
      let kept = Set(covers.keys.map { "\($0).png" })
      for name in (try? files.contentsOfDirectory(atPath: coverDirectory.path)) ?? []
      where !kept.contains(name) {
        try? files.removeItem(at: coverDirectory.appendingPathComponent(name))
      }
      try json.write(to: dataURL, options: .atomic)
      return true
    } catch {
      return false
    }
  }
}
