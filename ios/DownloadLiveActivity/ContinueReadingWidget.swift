// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, You can obtain one at http://mozilla.org/MPL/2.0/.

import SwiftUI
import UIKit
import WidgetKit

@main
struct KuchieWidgets: WidgetBundle {
  var body: some Widget {
    DownloadLiveActivityWidget()
    ContinueReadingWidget()
  }
}

/// Home Screen (small, medium) and Lock Screen widget: the series read last,
/// opened in the reader with one tap. Kuchie writes its rows, already in the
/// app's language, whenever it goes to the background.
struct ContinueReadingWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: ReadingWidgetStore.kind, provider: ContinueReadingProvider()) {
      ContinueReadingView(entry: $0)
    }
    .configurationDisplayName(GalleryText.name)
    .description(GalleryText.description)
    .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
  }
}

/// The widget gallery's texts, in the iPhone's language. They ship with the
/// widget (Widget.xcstrings, made from the app's ARB files by
/// tool/widget_strings.dart), as the gallery is read before Kuchie has
/// written any rows.
enum GalleryText {
  static let name = NSLocalizedString(
    "readingWidgetName", tableName: "Widget", value: "Continue reading", comment: "")
  static let description = NSLocalizedString(
    "readingWidgetDescription", tableName: "Widget", value: "Pick up where you left off.",
    comment: "")
  /// Shown by a widget placed before Kuchie has written rows.
  static let empty = NSLocalizedString(
    "readingWidgetEmpty", tableName: "Widget", value: "Read something in Kuchie to see it here.",
    comment: "")
}

struct ContinueReadingEntry: TimelineEntry {
  var date = Date()
  /// Nil until Kuchie has written its first rows.
  var data: ReadingWidgetData?
  var covers: [Int: UIImage] = [:]
  var isPlaceholder = false

  static func current() -> ContinueReadingEntry {
    let data = ReadingWidgetStore.load()
    var covers: [Int: UIImage] = [:]
    for item in data?.items ?? [] {
      if let url = ReadingWidgetStore.coverURL(item.id),
        let image = UIImage(contentsOfFile: url.path)
      {
        covers[item.id] = image
      }
    }
    return ContinueReadingEntry(data: data, covers: covers)
  }

  static let placeholder = ContinueReadingEntry(
    data: ReadingWidgetData(
      locked: false,
      labels: .init(title: "Kuchie", description: "", empty: "", locked: ""),
      items: (1...3).map {
        .init(id: $0, title: "Kuchie manga", chapter: "Chapter 10", progress: 0.4, newChapters: nil, link: "")
      }
    ),
    isPlaceholder: true
  )

  /// The gallery's example until Kuchie has written rows: the app icon in
  /// place of a cover, nothing of the reader's own. No chapter line: the
  /// gallery's description already says what the widget does.
  static var sample: ContinueReadingEntry {
    ContinueReadingEntry(
      data: ReadingWidgetData(
        locked: false,
        labels: .init(
          title: GalleryText.name, description: GalleryText.description, empty: "", locked: ""),
        items: [.init(id: 0, title: "Kuchie", chapter: "", progress: 0.4, newChapters: nil, link: "")]
      ),
      covers: UIImage(named: "WidgetSampleCover").map { [0: $0] } ?? [:]
    )
  }
}

struct ContinueReadingProvider: TimelineProvider {
  func placeholder(in context: Context) -> ContinueReadingEntry { .placeholder }

  func getSnapshot(in context: Context, completion: @escaping (ContinueReadingEntry) -> Void) {
    let entry = ContinueReadingEntry.current()
    // The widget gallery shows a sample until Kuchie has written rows.
    completion(context.isPreview && (entry.data?.items.isEmpty ?? true) ? .sample : entry)
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<ContinueReadingEntry>) -> Void) {
    // Kuchie asks for a reload whenever the rows change.
    completion(Timeline(entries: [.current()], policy: .never))
  }
}

private let accent = Color(red: 0.486, green: 0.482, blue: 1.0)

struct ContinueReadingView: View {
  @Environment(\.widgetFamily) private var family
  let entry: ContinueReadingEntry

  var body: some View {
    Group {
      if let data = entry.data, data.locked {
        Notice(symbol: "lock.fill", text: data.labels.locked)
      } else if let data = entry.data, let first = data.items.first {
        switch family {
        case .accessoryRectangular:
          LockScreenRow(title: data.labels.title, item: first)
        case .systemMedium:
          MediumLayout(data: data, covers: entry.covers)
        default:
          SmallLayout(item: first, cover: entry.covers[first.id])
        }
      } else {
        Notice(text: entry.data?.labels.empty ?? GalleryText.empty)
      }
    }
    .redacted(reason: entry.isPlaceholder ? .placeholder : [])
    .widgetURL(widgetURL)
    .widgetBackground(background)
  }

  private var widgetURL: URL? {
    guard let data = entry.data, !data.locked, let first = data.items.first else { return nil }
    return URL(string: first.link)
  }

  @ViewBuilder private var background: some View {
    if family == .accessoryRectangular {
      Color.clear
    } else if family == .systemSmall, let first = entry.data?.items.first,
      entry.data?.locked == false, let cover = entry.covers[first.id]
    {
      // The shade belongs to the background, so it reaches every edge; the
      // content sits inside the widget's margins. Both are sized to the
      // widget, not to the cover, which is taller than the widget.
      Color.clear
        .overlay { Image(uiImage: cover).resizable().scaledToFill() }
        .overlay {
          LinearGradient(
            stops: [
              .init(color: .clear, location: 0.2),
              .init(color: .black.opacity(0.35), location: 0.45),
              .init(color: .black.opacity(0.75), location: 0.75),
              .init(color: .black.opacity(0.85), location: 1),
            ],
            startPoint: .top, endPoint: .bottom)
        }
    } else {
      Color(.systemBackground)
    }
  }
}

/// The cover fills the widget; title and chapter sit on a shade at the
/// bottom so they read on any cover.
private struct SmallLayout: View {
  let item: ReadingWidgetData.Item
  let cover: UIImage?

  var body: some View {
    VStack(alignment: .leading, spacing: 2) {
      if let new = item.newChapters { Badge(text: new) }
      Spacer(minLength: 0)
      Text(item.title)
        .font(.subheadline.weight(.semibold))
        .lineLimit(2)
      if !item.chapter.isEmpty {
        Text(item.chapter)
          .font(.caption)
          .lineLimit(1)
          .opacity(0.85)
      }
      ProgressBar(value: item.progress, tint: .white).padding(.top, 4)
    }
    .foregroundStyle(cover == nil ? Color.primary : Color.white)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    .padding(14)
  }
}

/// The newest series large, with its cover, and the next two below it.
private struct MediumLayout: View {
  let data: ReadingWidgetData
  let covers: [Int: UIImage]

  var body: some View {
    let first = data.items[0]
    HStack(alignment: .top, spacing: 12) {
      CoverView(image: covers[first.id])
        .frame(width: 72)
        .frame(maxHeight: .infinity)
      VStack(alignment: .leading, spacing: 3) {
        HStack(spacing: 6) {
          Text(data.labels.title)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(accent)
            .textCase(.uppercase)
            .lineLimit(1)
          Spacer(minLength: 0)
          if let new = first.newChapters { Badge(text: new) }
        }
        Text(first.title).font(.headline).lineLimit(2)
        if !first.chapter.isEmpty {
          Text(first.chapter).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        ProgressBar(value: first.progress, tint: accent).padding(.vertical, 2)
        Spacer(minLength: 0)
        ForEach(data.items.dropFirst()) { item in
          Link(destination: URL(string: item.link) ?? URL(string: "kuchie://")!) {
            HStack(spacing: 4) {
              Text(item.title).font(.caption.weight(.medium)).lineLimit(1)
              Spacer(minLength: 4)
              Text(item.chapter).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                .layoutPriority(-1)
            }
          }
        }
      }
    }
    .padding(14)
  }
}

private struct LockScreenRow: View {
  let title: String
  let item: ReadingWidgetData.Item

  var body: some View {
    VStack(alignment: .leading, spacing: 1) {
      Text(title).font(.caption2).widgetAccentable().lineLimit(1)
      Text(item.title).font(.headline).lineLimit(1)
      if !item.chapter.isEmpty { Text(item.chapter).font(.caption).lineLimit(1) }
      ProgressView(value: item.progress).tint(.primary)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

private struct Notice: View {
  @Environment(\.widgetFamily) private var family
  /// An SF Symbol; nil shows Kuchie's icon.
  var symbol: String?
  let text: String

  var body: some View {
    if family == .accessoryRectangular {
      Label {
        Text(text)
      } icon: {
        if let symbol {
          Image(systemName: symbol)
        } else {
          // The Lock Screen draws in one colour: the scarf's outline.
          Image("IslandBookmarkScarf").renderingMode(.template).resizable().scaledToFit()
            .frame(width: 16, height: 16)
        }
      }
      .font(.caption)
    } else {
      VStack(spacing: 8) {
        if let symbol {
          Image(systemName: symbol).font(.title2).foregroundStyle(accent)
        } else {
          Image("WidgetAppIcon").resizable().frame(width: 40, height: 40)
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        Text(text).font(.caption).multilineTextAlignment(.center).foregroundStyle(.secondary)
      }
      .padding(14)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
  }
}

private struct CoverView: View {
  let image: UIImage?

  var body: some View {
    RoundedRectangle(cornerRadius: 8, style: .continuous)
      .fill(Color(.secondarySystemFill))
      .overlay {
        if let image {
          Image(uiImage: image).resizable().scaledToFill()
        } else {
          Image(systemName: "book.closed.fill").foregroundStyle(.secondary)
        }
      }
      .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
  }
}

private struct Badge: View {
  let text: String

  var body: some View {
    Text(text)
      .font(.caption2.weight(.bold))
      .foregroundStyle(.white)
      .lineLimit(1)
      .padding(.horizontal, 6)
      .padding(.vertical, 2)
      .background(accent, in: Capsule())
  }
}

private struct ProgressBar: View {
  let value: Double
  let tint: Color

  var body: some View {
    GeometryReader { proxy in
      ZStack(alignment: .leading) {
        Capsule().fill(tint.opacity(0.25))
        Capsule().fill(tint).frame(width: proxy.size.width * min(max(value, 0), 1))
      }
    }
    .frame(height: 4)
  }
}

private extension View {
  /// iOS 17 draws widget backgrounds itself (and removes them in StandBy and
  /// tinted modes); earlier versions take a plain background.
  @ViewBuilder
  func widgetBackground<Background: View>(_ background: Background) -> some View {
    if #available(iOSApplicationExtension 17.0, *) {
      containerBackground(for: .widget) { background }
    } else {
      self.background(background)
    }
  }
}
