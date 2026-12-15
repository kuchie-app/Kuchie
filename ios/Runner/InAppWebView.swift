// Copyright (c) 2026 Contributors to the Suwayomi project
//
// This Source Code Form is subject to the terms of the Mozilla Public
// License, v. 2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at http://mozilla.org/MPL/2.0/.

import AuthenticationServices
import Flutter
import NaturalLanguage
import SafariServices
import UIKit
import WebKit

final class InAppWebViewFactory: NSObject, FlutterPlatformViewFactory {
  private static let viewType = "kuchie/in_app_web_view"
  private let messenger: FlutterBinaryMessenger

  private init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
  }

  static func register(with registrar: FlutterPluginRegistrar) {
    registrar.register(InAppWebViewFactory(messenger: registrar.messenger()), withId: viewType)
    SafariPage.register(with: registrar.messenger())
    WebSignIn.register(with: registrar.messenger())
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    FlutterStandardMessageCodec.sharedInstance()
  }

  func create(
    withFrame frame: CGRect, viewIdentifier viewId: Int64, arguments args: Any?
  ) -> FlutterPlatformView {
    let parameters = args as? [String: Any] ?? [:]
    return InAppWebView(
      frame: frame,
      channel: FlutterMethodChannel(name: "\(Self.viewType)/\(viewId)", binaryMessenger: messenger),
      initialURL: (parameters["url"] as? String).flatMap { URL(string: $0) },
      userAgent: parameters["userAgent"] as? String,
      chrome: parameters
    )
  }
}

/// iOS's sign-in sheet, for a tracker's own login page: Safari's cookies, and the
/// kuchie:// address the site sends back to closes it.
private enum WebSignIn {
  private static var session: ASWebAuthenticationSession?
  private static let presenter = Presenter()

  static func register(with messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "kuchie/web_sign_in", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        guard call.method == "start" else { result(FlutterMethodNotImplemented); return }
        let arguments = call.arguments as? [String: Any]
        guard let url = URL(string: (arguments?["url"] as? String) ?? ""),
              let scheme = arguments?["scheme"] as? String
        else { result(FlutterError(code: "bad_url", message: nil, details: nil)); return }
        start(url, scheme: scheme, result: result)
      }
  }

  private static func start(_ url: URL, scheme: String, result: @escaping FlutterResult) {
    session?.cancel()
    let sheet = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme) { back, error in
      session = nil
      if let back { result(back.absoluteString); return }
      if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
        result(nil)
        return
      }
      result(FlutterError(code: "sign_in_failed", message: error?.localizedDescription, details: nil))
    }
    sheet.presentationContextProvider = presenter
    sheet.prefersEphemeralWebBrowserSession = false
    session = sheet
    if !sheet.start() {
      session = nil
      result(FlutterError(code: "sign_in_failed", message: "Could not open the sign-in sheet", details: nil))
    }
  }

  private final class Presenter: NSObject, ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
      UIApplication.shared.connectedScenes
        .compactMap({ $0 as? UIWindowScene }).flatMap(\.windows)
        .first(where: \.isKeyWindow) ?? ASPresentationAnchor()
    }
  }
}

/// iOS's own Safari view, for pages Kuchie needs nothing from.
private enum SafariPage {
  static func register(with messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "kuchie/safari_page", binaryMessenger: messenger)
      .setMethodCallHandler { call, result in
        guard call.method == "open" else { result(FlutterMethodNotImplemented); return }
        let arguments = call.arguments as? [String: Any]
        result(
          open((arguments?["url"] as? String) ?? "", dark: arguments?["dark"] as? Bool == true))
      }
  }

  /// False when there is nothing to show it on, so the caller can use the WebView.
  private static func open(_ address: String, dark: Bool) -> Bool {
    // Safari's view raises an exception for anything but a web address.
    guard let url = URL(string: address), ["http", "https"].contains(url.scheme?.lowercased()),
          url.host?.isEmpty == false,
          let window = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene }).flatMap(\.windows).first(where: \.isKeyWindow),
          var presenter = window.rootViewController
    else { return false }
    while let next = presenter.presentedViewController, !next.isBeingDismissed { presenter = next }
    if presenter is SFSafariViewController { return true }
    let page = SFSafariViewController(url: url)
    // Kuchie's theme, not the iPhone's: the status bar takes its color from it.
    page.overrideUserInterfaceStyle = dark ? .dark : .light
    presenter.present(page, animated: true)
    return true
  }
}

/// A web page with Safari's own chrome: a close button, the site and a page menu on top, and
/// back, share, reload and open-in-Safari below. Both bars step aside while the page scrolls
/// down and come back when it scrolls up.
private final class InAppWebView: NSObject, FlutterPlatformView, WKNavigationDelegate, WKUIDelegate {
  private let browser: BrowserChrome
  private let webView: WKWebView
  private let channel: FlutterMethodChannel
  private let hasCustomUserAgent: Bool
  private let hasServerWebView: Bool
  private var labels: [String: String] = [:]
  private var observations: [NSKeyValueObservation] = []
  private var lastAttemptedURL: URL?
  private var failed = false
  /// The page that failed never took the place of the one before it.
  private var failedBeforeShown = false
  private var goingThroughHistory = false
  /// Why, for the message; empty when iOS names no cause Kuchie explains.
  private var failure = ""
  /// Hosts switched from the menu, until this page closes; the site's settings decide else.
  private var desktopNow: [String: Bool] = [:]
  private var translating = false
  private var translated = false

  init(
    frame: CGRect, channel: FlutterMethodChannel, initialURL: URL?, userAgent: String?,
    chrome: [String: Any]
  ) {
    let configuration = WKWebViewConfiguration()
    configuration.preferences.javaScriptCanOpenWindowsAutomatically = false
    webView = WKWebView(frame: frame, configuration: configuration)
    browser = BrowserChrome(frame: frame, webView: webView)
    self.channel = channel
    hasCustomUserAgent = userAgent?.isEmpty == false
    hasServerWebView = chrome["serverWebView"] as? Bool == true
    super.init()

    if let userAgent, !userAgent.isEmpty {
      webView.customUserAgent = userAgent
    }
    webView.allowsBackForwardNavigationGestures = true
    webView.navigationDelegate = self
    webView.uiDelegate = self
    if #available(iOS 16.0, *) {
      webView.isFindInteractionEnabled = true
    }
    configure(chrome)
    wireButtons()

    observations = [
      webView.observe(\.estimatedProgress, options: [.new]) { [weak self] _, _ in self?.publishState() },
      webView.observe(\.isLoading, options: [.new]) { [weak self] _, _ in self?.publishState() },
      webView.observe(\.canGoBack, options: [.new]) { [weak self] _, _ in self?.publishState() },
      webView.observe(\.canGoForward, options: [.new]) { [weak self] _, _ in self?.publishState() },
      webView.observe(\.title, options: [.new]) { [weak self] _, _ in self?.publishState() },
      webView.observe(\.url, options: [.new]) { [weak self] _, _ in self?.publishState() },
    ]
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self else { result(nil); return }
      switch call.method {
      case "state": result(self.state())
      case "back": self.goBack(); result(nil)
      case "forward": self.webView.goForward(); result(nil)
      case "reload": self.reload(); result(nil)
      case "configure":
        self.configure(call.arguments as? [String: Any] ?? [:])
        result(nil)
      case "load":
        if let url = (call.arguments as? String).flatMap({ URL(string: $0) }), Self.isWebURL(url) {
          self.webView.load(URLRequest(url: url))
        }
        result(nil)
      case "pageTexts": self.pageTexts(result)
      case "setTexts": self.setTexts(call.arguments as? [String: Any] ?? [:], result)
      case "translationEnded":
        self.translating = false
        result(nil)
      default: result(FlutterMethodNotImplemented)
      }
    }
    if let initialURL, Self.isWebURL(initialURL) {
      lastAttemptedURL = initialURL
      webView.load(URLRequest(url: initialURL))
    } else {
      failed = true
    }
    refreshChrome()
  }

  deinit {
    observations.forEach { $0.invalidate() }
    channel.setMethodCallHandler(nil)
  }

  func view() -> UIView { browser }

  private func configure(_ chrome: [String: Any]) {
    if let labels = chrome["labels"] as? [String: String] { self.labels = labels }
    browser.apply(
      dark: chrome["dark"] as? Bool,
      rtl: chrome["rtl"] as? Bool,
      topPadding: (chrome["topPadding"] as? NSNumber).map { CGFloat($0.doubleValue) },
      bottomPadding: (chrome["bottomPadding"] as? NSNumber).map { CGFloat($0.doubleValue) }
    )
    browser.closeButton.accessibilityLabel = labels["close"]
    browser.menuButton.accessibilityLabel = labels["menu"]
    browser.backButton.accessibilityLabel = labels["back"]
    browser.shareButton.accessibilityLabel = labels["share"]
    browser.browserButton.accessibilityLabel = labels["openInBrowser"]
    browser.zoomOutButton.accessibilityLabel = labels["zoomOut"]
    browser.zoomInButton.accessibilityLabel = labels["zoomIn"]
    browser.zoomDoneButton.accessibilityLabel = labels["close"]
    refreshChrome()
  }

  private func wireButtons() {
    browser.closeButton.addAction(UIAction { [weak self] _ in self?.send("close") }, for: .primaryActionTriggered)
    browser.browserButton.addAction(
      UIAction { [weak self] _ in self?.send("openInBrowser") }, for: .primaryActionTriggered)
    browser.reloadButton.addAction(
      UIAction { [weak self] _ in
        guard let self else { return }
        if self.webView.isLoading { self.webView.stopLoading() } else { self.reload() }
      }, for: .primaryActionTriggered)
    browser.backButton.addAction(
      UIAction { [weak self] _ in self?.goBack() }, for: .primaryActionTriggered)
    browser.zoomOutButton.addAction(
      UIAction { [weak self] _ in self?.stepZoom(-1) }, for: .primaryActionTriggered)
    browser.zoomInButton.addAction(
      UIAction { [weak self] _ in self?.stepZoom(1) }, for: .primaryActionTriggered)
    browser.zoomResetButton.addAction(
      UIAction { [weak self] _ in self?.setZoom(1) }, for: .primaryActionTriggered)
    browser.zoomDoneButton.addAction(
      UIAction { [weak self] _ in self?.browser.setZooming(false) }, for: .primaryActionTriggered)
    browser.shareButton.addAction(
      UIAction { [weak self] _ in self?.share() }, for: .primaryActionTriggered)
    // Rebuilt each time it opens, so zoom and desktop mode show what the page has now.
    browser.menuButton.menu = UIMenu(children: [
      UIDeferredMenuElement.uncached { [weak self] completion in
        completion(self?.pageMenu() ?? [])
      },
    ])
    browser.menuButton.showsMenuAsPrimaryAction = true
    // Long press on back lists the pages either side, as Safari does.
    browser.backButton.menu = UIMenu(children: [
      UIDeferredMenuElement.uncached { [weak self] completion in
        completion(self?.historyMenu() ?? [])
      },
    ])
  }

  /// Safari's own page menu: its rows, words, symbols and order.
  private func pageMenu() -> [UIMenuElement] {
    var sections = WebPageMenuRow.ordered.map { group in
      UIMenu(
        options: .displayInline,
        children: group.filter(\.isShown).compactMap { row($0) })
    }.filter { !$0.children.isEmpty }
    var rest: [UIMenuElement] = []
    if hasServerWebView {
      rest.append(
        UIAction(title: labels["openServerWebView"] ?? "", image: UIImage(systemName: "server.rack")) {
          [weak self] _ in self?.send("openServerWebView")
        })
    }
    rest.append(
      UIAction(title: labels["customizeMenu"] ?? "", image: UIImage(systemName: "slider.horizontal.3")) {
        [weak self] _ in
        guard let self else { return }
        WebPageMenuEditor(labels: self.labels).present(from: self.topController(), style: self.style)
      })
    sections.append(UIMenu(options: .displayInline, children: rest))
    return sections
  }

  private func row(_ row: WebPageMenuRow) -> UIMenuElement? {
    var title = labels[row.rawValue] ?? ""
    var subtitle: String?
    var image = row.symbol()
    var enabled = !failed && webView.url != nil
    let action: () -> Void
    switch row {
    case .translate:
      if translated { title = labels["showOriginal"] ?? "" }
      enabled = enabled && !translating
      action = { [weak self] in
        guard let self else { return }
        if self.translated { self.showOriginal() } else { self.send("translate") }
      }
    case .pageZoom:
      action = { [weak self] in self?.showZoom() }
    case .findOnPage:
      guard #available(iOS 16.0, *) else { return nil }
      action = { [weak self] in
        self?.webView.findInteraction?.presentFindNavigator(showingReplace: false)
      }
    case .connection:
      let secure = webView.hasOnlySecureContent
      image = row.symbol(secure: secure)
      subtitle = secure ? labels["connectionSecure"] : labels["connectionNotSecure"]
      action = { [weak self] in self?.showConnection() }
    case .requestDesktop:
      if isDesktop {
        title = labels["requestMobile"] ?? ""
        image = UIImage(systemName: "iphone")
      }
      // A custom user agent carries a Cloudflare clearance; switching it would void the cookie.
      enabled = enabled && !hasCustomUserAgent
      action = { [weak self] in self?.toggleDesktop() }
    case .siteSettings:
      action = { [weak self] in self?.showSiteSettings() }
    case .reportIssue:
      enabled = webView.url != nil
      action = { [weak self] in self?.send("reportIssue") }
    }
    return UIAction(
      title: title, subtitle: subtitle, image: image, attributes: enabled ? [] : .disabled
    ) { _ in action() }
  }

  private var style: UIUserInterfaceStyle { browser.traitCollection.userInterfaceStyle }
  private var host: String { (webView.url ?? lastAttemptedURL)?.host ?? "" }

  private func showSiteSettings() {
    let host = host
    WebSiteSettingsSheet(
      host: host, labels: labels, zoomSteps: Self.zoomSteps, canRequestDesktop: !hasCustomUserAgent,
      onDesktop: { [weak self] in
        self?.desktopNow[host] = nil
        self?.loadAgain()
      },
      onZoom: { [weak self] in self?.applyZoom() },
      onCleared: { [weak self] in self?.loadAgain() }
    ).present(from: topController(), style: style)
  }

  private func showConnection() {
    guard let url = webView.url else { return }
    var lines = [
      (webView.hasOnlySecureContent ? labels["connectionSecure"] : labels["connectionNotSecure"]) ?? "",
    ]
    let chain = webView.serverTrust.flatMap { SecTrustCopyCertificateChain($0) as? [SecCertificate] } ?? []
    if let site = chain.first.flatMap({ SecCertificateCopySubjectSummary($0) as String? }) {
      lines.append("\(labels["certificate"] ?? ""): \(site)")
    }
    if chain.count > 1, let issuer = SecCertificateCopySubjectSummary(chain[1]) as String? {
      lines.append("\(labels["certificateIssuer"] ?? ""): \(issuer)")
    }
    let alert = UIAlertController(
      title: url.host, message: lines.joined(separator: "\n"), preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: labels["close"], style: .default))
    alert.overrideUserInterfaceStyle = style
    topController()?.present(alert, animated: true)
  }

  private func topController() -> UIViewController? {
    var top = browser.window?.rootViewController
    while let next = top?.presentedViewController { top = next }
    return top
  }

  // MARK: Translation

  /// The texts the page shows, kept beside their places for [setTexts].
  private static let collectTexts = """
    const skip = 'script,style,noscript,textarea,code,pre,[translate=no],.notranslate';
    const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
    const nodes = [];
    while (nodes.length < 1500 && walker.nextNode()) {
      const node = walker.currentNode, parent = node.parentElement;
      if (!parent || !/\\p{L}{2}/u.test(node.data) || parent.closest(skip)) continue;
      if (!parent.getClientRects().length) continue;
      nodes.push(node);
    }
    window.kuchieTexts = nodes.map((node) => ({ node, text: node.data }));
    return nodes.map((node) => node.data.trim());
    """

  private static let replaceTexts = """
    texts.forEach((text, index) => {
      const entry = (window.kuchieTexts || [])[from + index];
      if (!entry || entry.node.data !== entry.text) return;
      entry.node.data = entry.text.match(/^\\s*/)[0] + text + entry.text.match(/\\s*$/)[0];
      entry.shown = entry.node.data;
    });
    """

  private static let restoreTexts = """
    for (const entry of window.kuchieTexts || []) {
      if (entry.shown !== undefined && entry.node.data === entry.shown) entry.node.data = entry.text;
    }
    window.kuchieTexts = undefined;
    """

  private func pageTexts(_ result: @escaping FlutterResult) {
    translating = true
    webView.callAsyncJavaScript(Self.collectTexts, in: nil, in: .defaultClient) { outcome in
      guard case .success(let value) = outcome, let texts = value as? [String] else {
        result(nil)
        return
      }
      let recognizer = NLLanguageRecognizer()
      recognizer.processString(String(texts.joined(separator: "\n").prefix(4000)))
      var page: [String: Any] = ["texts": texts]
      page["language"] = recognizer.dominantLanguage?.rawValue
      result(page)
    }
  }

  private func setTexts(_ arguments: [String: Any], _ result: @escaping FlutterResult) {
    // Another page meanwhile, or the original is wanted back.
    guard translating else {
      result(false)
      return
    }
    translated = true
    webView.callAsyncJavaScript(
      Self.replaceTexts,
      arguments: ["texts": arguments["texts"] ?? [], "from": arguments["from"] ?? 0],
      in: nil, in: .defaultClient
    ) { _ in result(true) }
  }

  private func showOriginal() {
    translating = false
    translated = false
    webView.callAsyncJavaScript(Self.restoreTexts, in: nil, in: .defaultClient) { _ in }
  }

  private func historyMenu() -> [UIMenuElement] {
    let list = webView.backForwardList
    let item: (WKBackForwardListItem, String) -> UIAction = { [weak self] entry, symbol in
      UIAction(
        title: entry.title?.isEmpty == false ? entry.title! : entry.url.host ?? entry.url.absoluteString,
        image: UIImage(systemName: symbol)
      ) { _ in self?.webView.go(to: entry) }
    }
    let forward = list.forwardList.prefix(5).reversed().map { item($0, "arrow.forward") }
    let back = list.backList.suffix(10).reversed().map { item($0, "arrow.backward") }
    return [
      UIMenu(options: .displayInline, children: forward),
      UIMenu(options: .displayInline, children: back),
    ]
  }

  private static let zoomSteps: [CGFloat] = [0.5, 0.75, 0.85, 1, 1.15, 1.25, 1.5, 1.75, 2, 2.5, 3]

  private func showZoom() {
    refreshZoom()
    browser.setZooming(true)
  }

  private func stepZoom(_ direction: Int) {
    let zoom = webView.pageZoom
    let next = direction > 0
      ? Self.zoomSteps.first { $0 > zoom + 0.001 }
      : Self.zoomSteps.last { $0 < zoom - 0.001 }
    if let next { setZoom(next) }
  }

  /// Kept for the site, as Safari does.
  private func setZoom(_ zoom: CGFloat) {
    WebSiteSettings.setZoom(zoom, for: host)
    applyZoom()
  }

  private func applyZoom() {
    let zoom = WebSiteSettings.zoom(host)
    if abs(webView.pageZoom - zoom) > 0.001 { webView.pageZoom = zoom }
    refreshZoom()
  }

  private func refreshZoom() {
    let zoom = webView.pageZoom
    browser.zoomResetButton.configuration?.title = WebSiteSettingsSheet.percent(zoom)
    browser.zoomOutButton.isEnabled = zoom > (Self.zoomSteps.first ?? 0) + 0.001
    browser.zoomInButton.isEnabled = zoom < (Self.zoomSteps.last ?? 0) - 0.001
  }

  private var isDesktop: Bool { desktopNow[host] ?? WebSiteSettings.desktop(host) }

  private func toggleDesktop() {
    desktopNow[host] = !isDesktop
    loadAgain()
  }

  /// A fresh request, as the page for another device has to be asked for.
  private func loadAgain() {
    if let url = webView.url ?? lastAttemptedURL {
      webView.load(URLRequest(url: url))
    }
  }

  /// A link that failed left its page in place behind the message: back is that page.
  private var returnsToShownPage: Bool {
    failed && failedBeforeShown && !goingThroughHistory && webView.backForwardList.currentItem != nil
  }

  private var canGoBack: Bool { returnsToShownPage || webView.canGoBack }

  private func goBack() {
    guard returnsToShownPage else { webView.goBack(); return }
    failed = false
    lastAttemptedURL = webView.url
    publishState()
  }

  private func reload() {
    // Stopped before its first page, there is nothing to reload yet.
    if failed || webView.backForwardList.currentItem == nil, let url = lastAttemptedURL {
      webView.load(URLRequest(url: url))
    } else {
      webView.reload()
    }
  }

  private func share() {
    guard let url = (failed ? lastAttemptedURL : webView.url) ?? lastAttemptedURL,
          let presenter = topController()
    else { return }
    let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
    sheet.popoverPresentationController?.sourceView = browser.shareButton
    sheet.popoverPresentationController?.sourceRect = browser.shareButton.bounds
    presenter.present(sheet, animated: true)
  }

  private func send(_ action: String) {
    channel.invokeMethod("action", arguments: action)
  }

  private static func isWebURL(_ url: URL) -> Bool {
    guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
      return false
    }
    return url.host?.isEmpty == false && url.user == nil && url.password == nil
  }

  private static let systemSchemes: Set<String> = [
    "mailto", "tel", "sms", "facetime", "facetime-audio", "itms-apps", "itms-appss", "maps",
  ]

  private static func opensInSystem(_ url: URL) -> Bool {
    guard let scheme = url.scheme?.lowercased() else { return false }
    if systemSchemes.contains(scheme) { return true }
    return scheme == "https" && url.host?.lowercased() == "apps.apple.com"
  }

  private func state() -> [String: Any] {
    [
      "url": (failed ? lastAttemptedURL : webView.url)?.absoluteString ?? "",
      "title": webView.title ?? "",
      "canGoBack": canGoBack,
      "canGoForward": webView.canGoForward,
      "loading": webView.isLoading,
      "progress": webView.estimatedProgress,
      "failed": failed,
      "failure": failed ? failure : "",
    ]
  }

  private func publishState() {
    refreshChrome()
    channel.invokeMethod("stateChanged", arguments: state())
  }

  private func refreshChrome() {
    let url = (failed ? lastAttemptedURL : webView.url) ?? lastAttemptedURL
    let host = url.map { url in
      let host = url.host ?? ""
      return url.port.map { "\(host):\($0)" } ?? host
    } ?? ""
    let loading = webView.isLoading && !failed
    browser.show(
      host: host, loading: loading, progress: CGFloat(webView.estimatedProgress),
      canGoBack: canGoBack, failed: failed
    )
    browser.reloadButton.accessibilityLabel = loading ? labels["stop"] : labels["reload"]
  }

  func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
               preferences: WKWebpagePreferences,
               decisionHandler: @escaping (WKNavigationActionPolicy, WKWebpagePreferences) -> Void) {
    guard let url = action.request.url else { decisionHandler(.cancel, preferences); return }
    if action.targetFrame?.isMainFrame == false && url.absoluteString == "about:blank" {
      decisionHandler(.allow, preferences)
      return
    }
    // Mail, phone and App Store links go to their apps, but only from a tap: a page
    // must not open other apps on its own.
    if action.navigationType == .linkActivated && Self.opensInSystem(url) {
      UIApplication.shared.open(url)
      decisionHandler(.cancel, preferences)
      return
    }
    guard Self.isWebURL(url) else { decisionHandler(.cancel, preferences); return }
    if action.targetFrame?.isMainFrame == true {
      lastAttemptedURL = url
      goingThroughHistory = action.navigationType == .backForward
    }
    if !hasCustomUserAgent {
      let site = action.targetFrame?.isMainFrame == true ? url.host ?? "" : host
      preferences.preferredContentMode =
        desktopNow[site] ?? WebSiteSettings.desktop(site) ? .desktop : .mobile
    }
    decisionHandler(.allow, preferences)
  }

  func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
               for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
    if action.targetFrame == nil, action.navigationType == .linkActivated,
       let url = action.request.url, Self.isWebURL(url) {
      webView.load(action.request)
    }
    return nil
  }

  func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
    failed = false
    translating = false
    translated = false
    browser.setCollapsed(false, animated: true)
    publishState()
  }

  func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
    // Moved from there by iOS when the page has a place to return to.
    browser.startAtTop()
    applyZoom()
  }

  func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
    publishState()
  }

  func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
               withError error: Error) {
    navigationFailed(error, beforeShown: true)
  }

  func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
    navigationFailed(error, beforeShown: false)
  }

  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
    failed = true
    failure = ""
    failedBeforeShown = false
    lastAttemptedURL = webView.url ?? lastAttemptedURL
    publishState()
  }

  private static func cause(of error: NSError) -> String {
    guard error.domain == NSURLErrorDomain else { return "" }
    switch error.code {
    case NSURLErrorNotConnectedToInternet, NSURLErrorDataNotAllowed, NSURLErrorInternationalRoamingOff:
      return "offline"
    case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed:
      return "notFound"
    case NSURLErrorTimedOut, NSURLErrorCannotConnectToHost, NSURLErrorNetworkConnectionLost:
      return "noAnswer"
    case NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateHasBadDate,
      NSURLErrorServerCertificateUntrusted, NSURLErrorServerCertificateHasUnknownRoot,
      NSURLErrorServerCertificateNotYetValid:
      return "notSecure"
    default:
      return ""
    }
  }

  private func navigationFailed(_ error: Error, beforeShown: Bool) {
    let error = error as NSError
    guard error.domain != NSURLErrorDomain || error.code != NSURLErrorCancelled else {
      publishState()
      return
    }
    failed = true
    failedBeforeShown = beforeShown
    failure = Self.cause(of: error)
    publishState()
  }
}

/// The page and the bars over it. Laid out by hand, so collapsing is one animated layout pass.
private final class BrowserChrome: UIView {
  let webView: WKWebView
  let closeButton: UIButton
  let menuButton: UIButton
  let backButton: UIButton
  let shareButton: UIButton
  let reloadButton: UIButton
  let browserButton: UIButton
  let zoomOutButton = BrowserChrome.plainButton(symbol: "minus")
  let zoomInButton = BrowserChrome.plainButton(symbol: "plus")
  let zoomResetButton = BrowserChrome.plainButton()
  let zoomDoneButton = BrowserChrome.plainButton(symbol: "xmark")

  private let topBar = UIView()
  private let topBlur = UIVisualEffectView()
  private let topShade = UIView()
  private let titleView = UIView()
  private let hostLabel = UILabel()
  private let progressTrack = UIView()
  private let progressFill = UIView()
  private let actions = BrowserChrome.glassCapsule()
  private let backGlass = BrowserChrome.glassCapsule()
  private let zoomGlass = BrowserChrome.glassCapsule()
  private let tapToExpand = UITapGestureRecognizer()

  private var dark = true
  private var rtl = false
  private var topPadding: CGFloat = 0
  private var bottomPadding: CGFloat = 0
  /// Space under the bottom buttons: they sit into the home-indicator area, like Safari.
  private var bottomGap: CGFloat { bottomPadding > 0 ? max(bottomPadding - 6, 8) : 16 }
  private var loading = false
  private var progress: CGFloat = 0
  private var failed = false
  private(set) var collapsed = false
  private var zooming = false
  private var lastOffset: CGFloat = 0
  private var travel: CGFloat = 0
  private var offsetObservation: NSKeyValueObservation?

  private static let barHeight: CGFloat = 54
  private static let collapsedBarHeight: CGFloat = 25
  private static let topButtonSize: CGFloat = 44
  private static let bottomButtonSize: CGFloat = 48
  private static let actionsWidth: CGFloat = 160
  private static let margin: CGFloat = 16
  private static let collapsedScale: CGFloat = 0.72

  init(frame: CGRect, webView: WKWebView) {
    self.webView = webView
    closeButton = Self.circleButton(symbol: "xmark", size: 20)
    menuButton = Self.circleButton(image: Self.pageMenuImage(), size: 20)
    backButton = Self.plainButton(symbol: "chevron.backward", size: 21)
    shareButton = Self.plainButton(symbol: "square.and.arrow.up")
    reloadButton = Self.plainButton(symbol: "arrow.clockwise")
    browserButton = Self.plainButton(symbol: "safari")
    super.init(frame: frame)

    backgroundColor = .clear
    webView.frame = bounds
    webView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    webView.scrollView.contentInsetAdjustmentBehavior = .never
    addSubview(webView)

    topShade.isUserInteractionEnabled = false
    topBar.addSubview(topBlur)
    topBar.addSubview(topShade)
    hostLabel.font = .systemFont(ofSize: 17, weight: .semibold)
    hostLabel.textAlignment = .center
    hostLabel.lineBreakMode = .byTruncatingHead
    hostLabel.accessibilityIdentifier = "kuchie.webview.host"
    titleView.addSubview(hostLabel)
    progressTrack.layer.cornerRadius = 2
    progressTrack.clipsToBounds = true
    progressFill.backgroundColor = .systemBlue
    progressFill.layer.cornerRadius = 2
    progressTrack.addSubview(progressFill)
    titleView.addSubview(progressTrack)
    titleView.isUserInteractionEnabled = false
    topBar.addSubview(titleView)
    topBar.addSubview(closeButton)
    topBar.addSubview(menuButton)
    tapToExpand.addTarget(self, action: #selector(expand))
    topBar.addGestureRecognizer(tapToExpand)
    addSubview(topBar)

    for button in [shareButton, reloadButton, browserButton] { actions.contentView.addSubview(button) }
    addSubview(actions)
    backGlass.contentView.addSubview(backButton)
    addSubview(backGlass)
    for button in zoomButtons { zoomGlass.contentView.addSubview(button) }
    zoomGlass.alpha = 0
    addSubview(zoomGlass)

    closeButton.accessibilityIdentifier = "kuchie.webview.close"
    menuButton.accessibilityIdentifier = "kuchie.webview.menu"
    backButton.accessibilityIdentifier = "kuchie.webview.back"
    shareButton.accessibilityIdentifier = "kuchie.webview.share"
    reloadButton.accessibilityIdentifier = "kuchie.webview.reload"
    browserButton.accessibilityIdentifier = "kuchie.webview.browser"

    offsetObservation = webView.scrollView.observe(\.contentOffset, options: [.new]) {
      [weak self] scrollView, _ in self?.scrolled(scrollView)
    }
    applyStyle()
  }

  required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

  deinit { offsetObservation?.invalidate() }

  func apply(dark: Bool?, rtl: Bool?, topPadding: CGFloat?, bottomPadding: CGFloat?) {
    if let dark { self.dark = dark }
    if let rtl { self.rtl = rtl }
    if let topPadding { self.topPadding = topPadding }
    if let bottomPadding { self.bottomPadding = bottomPadding }
    applyStyle()
    updateInsets()
    setNeedsLayout()
  }

  func show(host: String, loading: Bool, progress: CGFloat, canGoBack: Bool, failed: Bool) {
    hostLabel.text = host
    backButton.isEnabled = canGoBack
    let wasLoading = self.loading
    self.loading = loading
    self.failed = failed
    // Flutter's message shows through in its place.
    webView.isHidden = failed
    if failed { setCollapsed(false, animated: true) }
    let icon = loading ? "xmark" : "arrow.clockwise"
    reloadButton.configuration?.image = UIImage(systemName: icon)
    if loading && !wasLoading { self.progress = 0 }
    let target = loading ? max(progress, 0.08) : 1
    if wasLoading != loading {
      UIView.animate(withDuration: 0.25, delay: 0, options: [.beginFromCurrentState]) {
        self.progress = target
        self.layoutTitle()
      }
    } else if loading {
      UIView.animate(withDuration: 0.2, delay: 0, options: [.beginFromCurrentState, .curveEaseOut]) {
        self.progress = target
        self.layoutTitle()
      }
    } else {
      setNeedsLayout()
    }
  }

  private var zoomButtons: [UIButton] {
    [zoomOutButton, zoomResetButton, zoomInButton, zoomDoneButton]
  }

  /// The zoom steps take the place of the bottom buttons until they are closed.
  func setZooming(_ zooming: Bool) {
    guard zooming != self.zooming else { return }
    self.zooming = zooming
    UIView.animate(
      withDuration: 0.3, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: 0,
      options: [.beginFromCurrentState, .allowUserInteraction]
    ) { self.layoutChrome() }
  }

  @objc private func expand() {
    if collapsed { setCollapsed(false, animated: true) }
  }

  func setCollapsed(_ collapsed: Bool, animated: Bool) {
    guard collapsed != self.collapsed, !(collapsed && failed) else { return }
    self.collapsed = collapsed
    travel = 0
    let changes = {
      self.layoutChrome()
      self.updateInsets()
    }
    if animated {
      UIView.animate(
        withDuration: 0.35, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: 0,
        options: [.beginFromCurrentState, .allowUserInteraction], animations: changes)
    } else {
      changes()
    }
  }

  /// By a finger, not by the page.
  private static func isMoved(_ scrollView: UIScrollView) -> Bool {
    scrollView.isTracking || scrollView.isDragging || scrollView.isDecelerating
      || scrollView.isZooming
  }

  private func scrolled(_ scrollView: UIScrollView) {
    if scrollView.contentOffset.y == 0, !Self.isMoved(scrollView) {
      // Back and reload put a page that was never scrolled here, with its top under
      // the bar. Corrected once iOS is done placing it.
      DispatchQueue.main.async { [weak self] in
        if scrollView.contentOffset.y == 0, !Self.isMoved(scrollView) { self?.startAtTop() }
      }
      return
    }
    let top = -scrollView.adjustedContentInset.top
    let offset = scrollView.contentOffset.y
    defer { lastOffset = offset }
    guard Self.isMoved(scrollView) else { return }
    if offset <= top + 1 {
      setCollapsed(false, animated: true)
      return
    }
    let delta = offset - lastOffset
    if delta == 0 { return }
    // Count travel one way only, so a small wobble neither hides nor shows the bars.
    travel = (travel >= 0) == (delta >= 0) ? travel + delta : delta
    if travel > 24 && !collapsed {
      setCollapsed(true, animated: true)
    } else if travel < -24 && collapsed {
      setCollapsed(false, animated: true)
    }
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    UIView.performWithoutAnimation { layoutChrome() }
  }

  private func x(_ value: CGFloat, width: CGFloat) -> CGFloat {
    rtl ? bounds.width - value - width : value
  }

  private func layoutChrome() {
    let width = bounds.width
    let height = bounds.height
    let barHeight = topPadding + (collapsed ? Self.collapsedBarHeight : Self.barHeight)
    topBar.frame = CGRect(x: 0, y: 0, width: width, height: barHeight)
    topBlur.frame = topBar.bounds
    topShade.frame = topBar.bounds
    tapToExpand.isEnabled = collapsed

    let buttonY = topPadding + (Self.barHeight - Self.topButtonSize) / 2 - 2
    let size = Self.topButtonSize
    closeButton.bounds = CGRect(x: 0, y: 0, width: size, height: size)
    menuButton.bounds = closeButton.bounds
    closeButton.center = CGPoint(x: x(Self.margin, width: size) + size / 2, y: buttonY + size / 2)
    menuButton.center = CGPoint(
      x: x(width - Self.margin - size, width: size) + size / 2, y: buttonY + size / 2)
    let hidden = CGAffineTransform(scaleX: 0.6, y: 0.6).translatedBy(x: 0, y: -24)
    for button in [closeButton, menuButton] {
      button.alpha = collapsed ? 0 : 1
      button.transform = collapsed ? hidden : .identity
      button.isUserInteractionEnabled = !collapsed
    }

    let titleWidth = max(0, width - 2 * (Self.margin + size + 12))
    titleView.bounds = CGRect(x: 0, y: 0, width: titleWidth, height: 44)
    titleView.center = CGPoint(
      x: width / 2,
      y: collapsed ? topPadding + 9 : buttonY + size / 2)
    titleView.transform = collapsed
      ? CGAffineTransform(scaleX: Self.collapsedScale, y: Self.collapsedScale) : .identity
    layoutTitle()

    let bottomSize = Self.bottomButtonSize
    let bottomY = height - bottomGap - bottomSize / 2
    let away = bottomGap + bottomSize + 24
    let slide = CGAffineTransform(translationX: 0, y: collapsed || zooming ? away : 0)
    backGlass.bounds = CGRect(x: 0, y: 0, width: bottomSize, height: bottomSize)
    backButton.frame = backGlass.bounds
    backGlass.center = CGPoint(x: x(Self.margin, width: bottomSize) + bottomSize / 2, y: bottomY)
    actions.bounds = CGRect(x: 0, y: 0, width: Self.actionsWidth, height: bottomSize)
    actions.center = CGPoint(
      x: x(width - Self.margin - Self.actionsWidth, width: Self.actionsWidth) + Self.actionsWidth / 2,
      y: bottomY)
    let items = rtl ? [browserButton, reloadButton, shareButton] : [shareButton, reloadButton, browserButton]
    let slot = Self.actionsWidth / CGFloat(items.count)
    for (index, button) in items.enumerated() {
      button.frame = CGRect(x: CGFloat(index) * slot, y: 0, width: slot, height: bottomSize)
    }
    backGlass.transform = slide
    actions.transform = slide

    let widths: [CGFloat] = [56, 72, 56, 56]
    zoomGlass.bounds = CGRect(x: 0, y: 0, width: widths.reduce(0, +), height: bottomSize)
    zoomGlass.center = CGPoint(x: width / 2, y: bottomY)
    var left: CGFloat = 0
    for (button, width) in zip(zoomButtons, widths) {
      button.frame = CGRect(
        x: rtl ? zoomGlass.bounds.width - left - width : left, y: 0, width: width, height: bottomSize)
      left += width
    }
    zoomGlass.alpha = zooming ? 1 : 0
    zoomGlass.transform = zooming ? .identity : CGAffineTransform(translationX: 0, y: away)
  }

  private func layoutTitle() {
    let text = hostLabel.text ?? ""
    let font = hostLabel.font ?? .systemFont(ofSize: 17, weight: .semibold)
    let textWidth = min(
      titleView.bounds.width, ceil((text as NSString).size(withAttributes: [.font: font]).width))
    let showProgress = loading && !collapsed
    let center = titleView.bounds.height / 2
    hostLabel.frame = CGRect(
      x: 0, y: (showProgress ? center - 5 : center) - 12, width: titleView.bounds.width, height: 24)
    let trackWidth = max(textWidth, 120)
    progressTrack.frame = CGRect(
      x: (titleView.bounds.width - trackWidth) / 2, y: center + 13, width: trackWidth, height: 4)
    progressTrack.alpha = showProgress ? 1 : 0
    progressFill.frame = CGRect(
      x: rtl ? trackWidth * (1 - progress) : 0, y: 0, width: trackWidth * progress, height: 4)
  }

  func startAtTop() {
    webView.scrollView.contentOffset.y = -(topPadding + Self.barHeight)
  }

  private func updateInsets() {
    let top = topPadding + Self.barHeight
    let bottom = collapsed ? 0 : bottomGap + Self.bottomButtonSize + 8
    if #available(iOS 26.0, *) {
      webView.obscuredContentInsets = UIEdgeInsets(top: top, left: 0, bottom: bottom, right: 0)
    } else {
      // Changing the scroll inset mid-scroll makes the page jump, so the bottom stays reserved.
      let insets = UIEdgeInsets(
        top: top, left: 0, bottom: bottomGap + Self.bottomButtonSize + 8, right: 0)
      if webView.scrollView.contentInset != insets {
        webView.scrollView.contentInset = insets
        webView.scrollView.verticalScrollIndicatorInsets = insets
      }
    }
  }

  private func applyStyle() {
    let style: UIUserInterfaceStyle = dark ? .dark : .light
    // The page too: a site with a dark look follows Kuchie's theme, as in Safari.
    overrideUserInterfaceStyle = style
    if #available(iOS 26.0, *) {
      for capsule in [actions, backGlass, zoomGlass] {
        let glass = UIGlassEffect(style: .regular)
        glass.isInteractive = true
        // Plain glass turns white over a white page, whatever the theme.
        glass.tintColor = dark ? UIColor(white: 0.25, alpha: 0.55) : nil
        capsule.effect = glass
      }
    }
    topBlur.effect = UIBlurEffect(style: dark ? .systemUltraThinMaterialDark : .systemUltraThinMaterialLight)
    topShade.backgroundColor = dark ? UIColor(white: 0.12, alpha: 0.45) : UIColor(white: 0.97, alpha: 0.45)
    hostLabel.textColor = dark ? .white : .black
    progressTrack.backgroundColor = dark ? UIColor(white: 0, alpha: 0.55) : UIColor(white: 0, alpha: 0.12)
    for button in [backButton, shareButton, reloadButton, browserButton] + zoomButtons {
      button.configuration?.baseForegroundColor = dark ? .white : .label
    }
  }

  private static func glassCapsule() -> UIVisualEffectView {
    if #available(iOS 26.0, *) {
      let view = UIVisualEffectView()
      view.cornerConfiguration = .capsule()
      return view
    }
    let view = UIVisualEffectView(effect: UIBlurEffect(style: .systemThinMaterial))
    view.layer.cornerRadius = bottomButtonSize / 2
    view.layer.cornerCurve = .continuous
    view.clipsToBounds = true
    return view
  }

  private static func circleButton(symbol: String? = nil, image: UIImage? = nil, size: CGFloat) -> UIButton {
    var configuration: UIButton.Configuration
    if #available(iOS 26.0, *) {
      configuration = .glass()
    } else {
      configuration = .filled()
      configuration.background.backgroundColor = .clear
      configuration.background.visualEffect = UIBlurEffect(style: .systemThinMaterial)
    }
    configuration.cornerStyle = .capsule
    configuration.image = image ?? symbol.flatMap { UIImage(systemName: $0) }
    configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(
      pointSize: size, weight: .regular)
    configuration.baseForegroundColor = .label
    configuration.contentInsets = .zero
    return UIButton(configuration: configuration)
  }

  private static func plainButton(symbol: String? = nil, size: CGFloat = 19) -> UIButton {
    var configuration = UIButton.Configuration.plain()
    configuration.image = symbol.flatMap { UIImage(systemName: $0) }
    configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(
      pointSize: size, weight: .regular)
    configuration.baseForegroundColor = .label
    configuration.contentInsets = .zero
    return UIButton(configuration: configuration)
  }

  /// Safari's page menu mark: three lines, the last one short.
  private static func pageMenuImage() -> UIImage {
    let size = CGSize(width: 18, height: 14)
    return UIGraphicsImageRenderer(size: size).image { _ in
      UIColor.black.setFill()
      for (index, width) in [16.0, 16.0, 10.5].enumerated() {
        let rect = CGRect(x: 1, y: 1.5 + CGFloat(index) * 4.8, width: width, height: 2)
        UIBezierPath(roundedRect: rect, cornerRadius: 1).fill()
      }
    }.withRenderingMode(.alwaysTemplate)
  }
}
