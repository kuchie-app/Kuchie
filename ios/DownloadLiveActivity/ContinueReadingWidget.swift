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

/// Home Screen (small, medium, large) and Lock Screen widget: the series
/// read last, opened in the reader with one tap. Kuchie writes its rows,
/// already in the app's language, whenever it goes to the background.
struct ContinueReadingWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: ReadingWidgetStore.kind, provider: ContinueReadingProvider()) {
      ContinueReadingView(entry: $0)
    }
    .configurationDisplayName(GalleryText.name)
    .description(GalleryText.description)
    .supportedFamilies([
      .systemSmall, .systemMedium, .systemLarge,
      .accessoryRectangular, .accessoryCircular, .accessoryInline,
    ])
    // Each layout keeps its own 14-point margin, as on iOS 16, so the
    // covers have the room iOS 17's own margins would take.
    .contentMarginsDisabledIfAvailable()
  }
}

extension WidgetConfiguration {
  func contentMarginsDisabledIfAvailable() -> some WidgetConfiguration {
    if #available(iOSApplicationExtension 17.0, *) {
      return contentMarginsDisabled()
    } else {
      return self
    }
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
      items: (1...6).map {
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
        // One series fills the list; a shelf would show two empty places.
        style: "list",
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
        Notice(symbol: "lock.fill", text: data.labels.locked, short: data.labels.locked)
      } else if let data = entry.data, let first = data.items.first {
        switch family {
        case .accessoryRectangular:
          LockScreenRow(title: data.labels.title, item: first, next: data.labels.next)
        case .accessoryCircular:
          LockScreenCircle(item: first)
        case .accessoryInline:
          LockScreenInline(item: first)
        case .systemMedium:
          if data.shelf {
            ShelfLayout(data: data, covers: entry.covers, rows: 1)
          } else {
            MediumLayout(data: data, covers: entry.covers)
          }
        case .systemLarge:
          if data.shelf {
            ShelfLayout(data: data, covers: entry.covers, rows: 2)
          } else {
            LargeLayout(data: data, covers: entry.covers)
          }
        default:
          SmallLayout(item: first, cover: entry.covers[first.id], next: data.labels.next)
        }
      } else {
        Notice(text: entry.data?.labels.empty ?? GalleryText.empty, short: GalleryText.name)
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
    if family.isAccessory {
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
  let next: String?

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
      if item.next == true, let next {
        NextPill(text: next).padding(.top, 4)
      } else {
        ProgressBar(value: item.progress, tint: cover == nil ? accent : .white).padding(.top, 4)
      }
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
  /// The next two series below the first; the large widget lists its own.
  var rows = true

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
        if first.next == true, let next = data.labels.next {
          NextPill(text: next).padding(.vertical, 2)
        } else {
          ProgressBar(value: first.progress, tint: accent).padding(.vertical, 2)
        }
        Spacer(minLength: 0)
        ForEach(rows ? Array(data.items.dropFirst().prefix(2)) : []) { item in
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

/// Covers side by side, three to a row: one row on the medium widget, two
/// on the large one. Each cover opens its own series.
private struct ShelfLayout: View {
  let data: ReadingWidgetData
  let covers: [Int: UIImage]
  let rows: Int

  private let columns = 3

  var body: some View {
    let items = Array(data.items.prefix(rows * columns))
    VStack(alignment: .leading, spacing: 10) {
      if rows > 1 {
        Text(data.labels.title)
          .font(.caption2.weight(.semibold))
          .foregroundStyle(accent)
          .textCase(.uppercase)
          .lineLimit(1)
      }
      ForEach(0..<rows, id: \.self) { row in
        HStack(alignment: .top, spacing: 10) {
          ForEach(0..<columns, id: \.self) { column in
            let index = row * columns + column
            if index < items.count {
              ShelfItem(
                item: items[index], cover: covers[items[index].id], next: data.labels.next)
            } else {
              Color.clear.frame(maxWidth: .infinity)
            }
          }
        }
        .frame(maxHeight: .infinity)
      }
    }
    .padding(14)
  }
}

private struct ShelfItem: View {
  let item: ReadingWidgetData.Item
  let cover: UIImage?
  let next: String?

  var body: some View {
    Link(destination: URL(string: item.link) ?? URL(string: "kuchie://")!) {
      VStack(spacing: 4) {
        CoverView(image: cover)
          .aspectRatio(2 / 3, contentMode: .fit)
          .overlay(alignment: .topTrailing) {
            if let new = item.newChapters { Badge(text: new).padding(4) }
          }
          .overlay(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 3) {
              if item.next == true, let next {
                NextPill(text: next, compact: true)
              } else {
                if let number = item.number {
                  Text(number).font(.caption2.weight(.bold)).lineLimit(1)
                }
                ProgressBar(value: item.progress, tint: .white)
              }
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6)
            .padding(.top, 14)
            .padding(.bottom, 6)
            .background(
              LinearGradient(
                colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom))
          }
          .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        Text(item.title)
          .font(.caption2.weight(.semibold))
          .lineLimit(1)
      }
      .frame(maxWidth: .infinity)
    }
  }
}

/// The newest series large, as on the medium widget, and up to four more
/// in rows with their covers, as many as the widget has room for.
private struct LargeLayout: View {
  let data: ReadingWidgetData
  let covers: [Int: UIImage]

  var body: some View {
    let rest = Array(data.items.dropFirst().prefix(4))
    VStack(alignment: .leading, spacing: 0) {
      MediumLayout(data: data, covers: covers, rows: false)
        .frame(height: 150)
      GeometryReader { proxy in
        let count = min(rest.count, max(0, Int((proxy.size.height + 10) / 52)))
        VStack(alignment: .leading, spacing: 10) {
          ForEach(rest.prefix(count)) { item in
            Link(destination: URL(string: item.link) ?? URL(string: "kuchie://")!) {
              HStack(spacing: 10) {
                CoverView(image: covers[item.id]).frame(width: 28, height: 42)
                VStack(alignment: .leading, spacing: 2) {
                  Text(item.title).font(.subheadline.weight(.medium)).lineLimit(1)
                  if !item.chapter.isEmpty {
                    Text(item.chapter).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                  }
                }
                Spacer(minLength: 4)
                if let new = item.newChapters {
                  Badge(text: new)
                } else if item.next == true {
                  Image(systemName: "play.circle.fill").foregroundStyle(accent)
                }
              }
            }
          }
        }
      }
      .padding(.horizontal, 14)
      .padding(.bottom, 14)
    }
  }
}

private struct LockScreenRow: View {
  let title: String
  let item: ReadingWidgetData.Item
  let next: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 1) {
      Text(title).font(.caption2).widgetAccentable().lineLimit(1)
      Text(item.title).font(.headline).lineLimit(1)
      if !item.chapter.isEmpty { Text(item.chapter).font(.caption).lineLimit(1) }
      if item.next == true, let next {
        Label(next, systemImage: "play.fill").font(.caption.weight(.semibold)).lineLimit(1)
      } else {
        ProgressView(value: item.progress).tint(.primary)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// The round Lock Screen widget: how far into the chapter, around its
/// number.
private struct LockScreenCircle: View {
  let item: ReadingWidgetData.Item

  var body: some View {
    Gauge(value: min(max(item.progress, 0), 1)) {
      EmptyView()
    } currentValueLabel: {
      if item.next == true {
        Image(systemName: "play.fill")
      } else if let number = item.number {
        Text(number).minimumScaleFactor(0.5)
      } else {
        ScarfGlyph(size: 14)
      }
    }
    .gaugeStyle(.accessoryCircularCapacity)
  }
}

/// The one line above the clock.
private struct LockScreenInline: View {
  let item: ReadingWidgetData.Item

  var body: some View {
    Label {
      Text(item.number.map { "\($0) · \(item.title)" } ?? item.title)
    } icon: {
      Image(systemName: item.next == true ? "play.fill" : "book")
    }
  }
}

private struct Notice: View {
  @Environment(\.widgetFamily) private var family
  /// An SF Symbol; nil shows Kuchie's icon.
  var symbol: String?
  let text: String
  /// For the one line above the clock.
  var short: String

  var body: some View {
    if family == .accessoryInline {
      Label {
        Text(short)
      } icon: {
        Image(systemName: symbol ?? "book")
      }
    } else if family == .accessoryCircular {
      ZStack {
        AccessoryWidgetBackground()
        if let symbol {
          Image(systemName: symbol).font(.title3)
        } else {
          ScarfGlyph(size: 24)
        }
      }
    } else if family == .accessoryRectangular {
      Label {
        Text(text)
      } icon: {
        if let symbol {
          Image(systemName: symbol)
        } else {
          ScarfGlyph(size: 16)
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

/// The Lock Screen draws in one colour: the scarf's outline.
private struct ScarfGlyph: View {
  let size: CGFloat

  var body: some View {
    Image("IslandBookmarkScarf").renderingMode(.template).resizable().scaledToFit()
      .frame(width: size, height: size)
  }
}

/// "Next chapter", where a finished chapter's progress bar would be.
private struct NextPill: View {
  let text: String
  /// Inside a shelf cover: no fill, as the cover's shade is behind it.
  var compact = false

  var body: some View {
    HStack(spacing: 4) {
      Image(systemName: "play.fill").font(.system(size: 9, weight: .bold))
      Text(text).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
    }
    .foregroundStyle(.white)
    .padding(.horizontal, compact ? 0 : 8)
    .padding(.vertical, compact ? 0 : 3)
    .background(compact ? Color.clear : accent, in: Capsule())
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

private extension WidgetFamily {
  var isAccessory: Bool {
    self == .accessoryRectangular || self == .accessoryCircular || self == .accessoryInline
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
