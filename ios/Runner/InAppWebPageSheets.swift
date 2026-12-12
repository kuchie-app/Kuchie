// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at http://mozilla.org/MPL/2.0/.

import UIKit
import WebKit

/// What the reader chose for each site, kept like Safari keeps it.
enum WebSiteSettings {
  private static let key = "kuchie.webview.sites"

  static func desktop(_ host: String) -> Bool { value(host, "desktop") as? Bool ?? false }
  static func zoom(_ host: String) -> CGFloat { CGFloat(value(host, "zoom") as? Double ?? 1) }

  static func setDesktop(_ desktop: Bool, for host: String) {
    set(desktop ? true : nil, host, "desktop")
  }

  static func setZoom(_ zoom: CGFloat, for host: String) {
    set(abs(zoom - 1) < 0.001 ? nil : Double(zoom), host, "zoom")
  }

  private static var sites: [String: [String: Any]] {
    UserDefaults.standard.dictionary(forKey: key) as? [String: [String: Any]] ?? [:]
  }

  private static func value(_ host: String, _ name: String) -> Any? { sites[host]?[name] }

  private static func set(_ value: Any?, _ host: String, _ name: String) {
    guard !host.isEmpty else { return }
    var all = sites
    var site = all[host] ?? [:]
    site[name] = value
    all[host] = site.isEmpty ? nil : site
    UserDefaults.standard.set(all, forKey: key)
  }
}

/// The rows of the page menu, in Safari's groups and order until the reader changes them.
enum WebPageMenuRow: String, CaseIterable {
  case translate, pageZoom, findOnPage, connection, requestDesktop, siteSettings, reportIssue

  private static let groups: [[WebPageMenuRow]] = [
    [.translate], [.pageZoom, .findOnPage], [.connection, .requestDesktop, .siteSettings, .reportIssue],
  ]
  private static let orderKey = "kuchie.webview.menu.order"
  private static let hiddenKey = "kuchie.webview.menu.hidden"

  static var ordered: [[WebPageMenuRow]] {
    get {
      let order = UserDefaults.standard.stringArray(forKey: orderKey) ?? []
      let place: (WebPageMenuRow) -> Int = { order.firstIndex(of: $0.rawValue) ?? allCases.count }
      return groups.map { group in
        group.enumerated()
          .sorted { (place($0.element), $0.offset) < (place($1.element), $1.offset) }
          .map(\.element)
      }
    }
    set { UserDefaults.standard.set(newValue.joined().map(\.rawValue), forKey: orderKey) }
  }

  static var hidden: Set<String> {
    get { Set(UserDefaults.standard.stringArray(forKey: hiddenKey) ?? []) }
    set { UserDefaults.standard.set(newValue.sorted(), forKey: hiddenKey) }
  }

  static var isCustomized: Bool {
    UserDefaults.standard.object(forKey: orderKey) != nil || !hidden.isEmpty
  }

  static func reset() {
    UserDefaults.standard.removeObject(forKey: orderKey)
    UserDefaults.standard.removeObject(forKey: hiddenKey)
  }

  var isShown: Bool { !Self.hidden.contains(rawValue) }

  func symbol(secure: Bool = true) -> UIImage? {
    switch self {
    case .translate: return UIImage(systemName: "translate") ?? UIImage(systemName: "character.bubble")
    case .pageZoom: return UIImage(systemName: "plus.magnifyingglass")
    case .findOnPage: return UIImage(systemName: "doc.text.magnifyingglass")
    case .connection:
      return secure
        ? UIImage(systemName: "lock.badge.checkmark") ?? UIImage(systemName: "lock")
        : UIImage(systemName: "lock.open")
    case .requestDesktop: return UIImage(systemName: "desktopcomputer")
    case .siteSettings: return UIImage(systemName: "gear")
    case .reportIssue: return UIImage(systemName: "exclamationmark.bubble")
    }
  }
}

/// A sheet over the page, half the screen until it is dragged up.
class WebPageSheet: UITableViewController {
  let labels: [String: String]

  init(labels: [String: String], title: String?) {
    self.labels = labels
    super.init(style: .insetGrouped)
    self.title = title
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  override func viewDidLoad() {
    super.viewDidLoad()
    navigationItem.rightBarButtonItem = UIBarButtonItem(
      systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
  }

  func present(from presenter: UIViewController?, style: UIUserInterfaceStyle) {
    let navigation = UINavigationController(rootViewController: self)
    navigation.overrideUserInterfaceStyle = style
    if let sheet = navigation.sheetPresentationController {
      sheet.detents = [.medium(), .large()]
      // The glass behind the rows takes its tone from here, not from the controller.
      if #available(iOS 17.0, *) {
        sheet.traitOverrides.userInterfaceStyle = style
      } else {
        sheet.overrideTraitCollection = UITraitCollection(userInterfaceStyle: style)
      }
    }
    presenter?.present(navigation, animated: true)
  }
}

/// What to do on one site: its desktop page, its zoom, and what it left on this device.
final class WebSiteSettingsSheet: WebPageSheet {
  private let host: String
  private let zoomSteps: [CGFloat]
  private let onDesktop: () -> Void
  private let onZoom: () -> Void
  private let onCleared: () -> Void
  private let canRequestDesktop: Bool
  private var cleared = false

  init(
    host: String, labels: [String: String], zoomSteps: [CGFloat], canRequestDesktop: Bool,
    onDesktop: @escaping () -> Void, onZoom: @escaping () -> Void, onCleared: @escaping () -> Void
  ) {
    self.host = host
    self.zoomSteps = zoomSteps
    self.canRequestDesktop = canRequestDesktop
    self.onDesktop = onDesktop
    self.onZoom = onZoom
    self.onCleared = onCleared
    super.init(labels: labels, title: labels["siteSettingsTitle"])
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  override func numberOfSections(in tableView: UITableView) -> Int { 2 }

  override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    section == 0 ? 2 : 1
  }

  override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
    section == 0 ? host : nil
  }

  override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
    section == 1 ? labels["clearDataNote"] : nil
  }

  override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
    let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
    var content = cell.defaultContentConfiguration()
    switch (indexPath.section, indexPath.row) {
    case (0, 0):
      content.text = labels["requestDesktop"]
      let toggle = UISwitch()
      toggle.isOn = WebSiteSettings.desktop(host)
      toggle.isEnabled = canRequestDesktop
      toggle.addAction(
        UIAction { [weak self, weak toggle] _ in
          guard let self, let toggle else { return }
          WebSiteSettings.setDesktop(toggle.isOn, for: self.host)
          self.onDesktop()
        }, for: .valueChanged)
      cell.accessoryView = toggle
      cell.selectionStyle = .none
    case (0, _):
      content.text = labels["pageZoom"]
      cell.accessoryView = zoomButton()
      cell.selectionStyle = .none
    default:
      content.text = cleared ? labels["dataCleared"] : labels["clearData"]
      content.textProperties.color = cleared ? .secondaryLabel : .systemRed
      cell.selectionStyle = cleared ? .none : .default
    }
    cell.contentConfiguration = content
    return cell
  }

  private func zoomButton() -> UIButton {
    var configuration = UIButton.Configuration.plain()
    configuration.title = Self.percent(WebSiteSettings.zoom(host))
    configuration.image = UIImage(systemName: "chevron.up.chevron.down")
    configuration.imagePlacement = .trailing
    configuration.imagePadding = 4
    configuration.preferredSymbolConfigurationForImage = .init(textStyle: .footnote)
    configuration.baseForegroundColor = .secondaryLabel
    configuration.contentInsets.trailing = 0
    let button = UIButton(configuration: configuration)
    let current = WebSiteSettings.zoom(host)
    button.menu = UIMenu(children: zoomSteps.map { step in
      UIAction(title: Self.percent(step), state: abs(step - current) < 0.001 ? .on : .off) {
        [weak self] _ in
        guard let self else { return }
        WebSiteSettings.setZoom(step, for: self.host)
        self.onZoom()
        self.tableView.reloadRows(at: [IndexPath(row: 1, section: 0)], with: .none)
      }
    })
    button.showsMenuAsPrimaryAction = true
    button.sizeToFit()
    return button
  }

  static func percent(_ zoom: CGFloat) -> String { "\(Int((zoom * 100).rounded()))%" }

  override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
    tableView.deselectRow(at: indexPath, animated: true)
    guard indexPath.section == 1, !cleared else { return }
    let alert = UIAlertController(
      title: labels["clearData"], message: "\(host)\n\(labels["clearDataNote"] ?? "")",
      preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: labels["cancel"], style: .cancel))
    alert.addAction(
      UIAlertAction(title: labels["clear"], style: .destructive) { [weak self] _ in self?.clear() })
    present(alert, animated: true)
  }

  private func clear() {
    let store = WKWebsiteDataStore.default()
    let types = WKWebsiteDataStore.allWebsiteDataTypes()
    let host = host.lowercased()
    store.fetchDataRecords(ofTypes: types) { [weak self] records in
      // A record is named by its registrable domain, such as example.com for www.example.com.
      let site = records.filter {
        let name = $0.displayName.lowercased()
        return host == name || host.hasSuffix(".\(name)")
      }
      store.removeData(ofTypes: types, for: site) {
        self?.cleared = true
        self?.tableView.reloadSections(IndexSet(integer: 1), with: .automatic)
        self?.onCleared()
      }
    }
  }
}

/// Which rows the page menu shows, and in what order.
final class WebPageMenuEditor: WebPageSheet {
  private var groups = WebPageMenuRow.ordered

  init(labels: [String: String]) {
    super.init(labels: labels, title: labels["customizeMenu"])
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  override func viewDidLoad() {
    super.viewDidLoad()
    tableView.isEditing = true
    navigationItem.leftBarButtonItem = UIBarButtonItem(
      title: labels["reset"],
      primaryAction: UIAction { [weak self] _ in
        WebPageMenuRow.reset()
        self?.groups = WebPageMenuRow.ordered
        self?.tableView.reloadData()
        self?.refreshReset()
      })
    refreshReset()
  }

  private func refreshReset() {
    navigationItem.leftBarButtonItem?.isEnabled = WebPageMenuRow.isCustomized
  }

  override func numberOfSections(in tableView: UITableView) -> Int { groups.count }

  override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
    groups[section].count
  }

  override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
    let row = groups[indexPath.section][indexPath.row]
    let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
    var content = cell.defaultContentConfiguration()
    content.text = labels[row.rawValue]
    content.image = row.symbol()
    content.imageProperties.tintColor = .label
    content.imageProperties.reservedLayoutSize.width = 28
    cell.contentConfiguration = content
    cell.selectionStyle = .none
    let toggle = UISwitch()
    toggle.isOn = row.isShown
    toggle.accessibilityLabel = labels[row.rawValue]
    toggle.addAction(
      UIAction { [weak self, weak toggle] _ in
        if toggle?.isOn == true {
          WebPageMenuRow.hidden.remove(row.rawValue)
        } else {
          WebPageMenuRow.hidden.insert(row.rawValue)
        }
        self?.refreshReset()
      }, for: .valueChanged)
    cell.editingAccessoryView = toggle
    return cell
  }

  override func tableView(
    _ tableView: UITableView, editingStyleForRowAt indexPath: IndexPath
  ) -> UITableViewCell.EditingStyle { .none }

  override func tableView(
    _ tableView: UITableView, shouldIndentWhileEditingRowAt indexPath: IndexPath
  ) -> Bool { false }

  override func tableView(_ tableView: UITableView, canMoveRowAt indexPath: IndexPath) -> Bool {
    groups[indexPath.section].count > 1
  }

  override func tableView(
    _ tableView: UITableView, targetIndexPathForMoveFromRowAt source: IndexPath,
    toProposedIndexPath proposed: IndexPath
  ) -> IndexPath {
    // A row stays between its separators, as in Safari's menu.
    if proposed.section < source.section { return IndexPath(row: 0, section: source.section) }
    if proposed.section > source.section {
      return IndexPath(row: groups[source.section].count - 1, section: source.section)
    }
    return proposed
  }

  override func tableView(
    _ tableView: UITableView, moveRowAt source: IndexPath, to destination: IndexPath
  ) {
    let row = groups[source.section].remove(at: source.row)
    groups[destination.section].insert(row, at: destination.row)
    WebPageMenuRow.ordered = groups
    refreshReset()
  }
}
