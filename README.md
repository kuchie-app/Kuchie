<p align="center">
  <img src="ios/Runner/Assets.xcassets/AppIcon.appiconset/Default.png" width="120" alt="Kuchie app icon">
</p>

<h1 align="center">Kuchie</h1>

<p align="center">
  A reader for manga and webtoons on iPhone, with Apple Liquid Glass controls on iOS 26, and on Android, with Material 3 Expressive.
</p>

<p align="center">
  <a href="https://github.com/kuchie-app/Kuchie/actions/workflows/ci.yml"><img src="https://github.com/kuchie-app/Kuchie/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="https://github.com/kuchie-app/Kuchie/releases/latest"><img src="https://img.shields.io/github/v/release/kuchie-app/Kuchie" alt="Latest release"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MPL--2.0-blue" alt="License: MPL-2.0"></a>
  <img src="https://img.shields.io/badge/platform-iOS%20%7C%20Android-lightgrey" alt="Platform: iOS and Android">
</p>

---
<img width="1920" height="1080" alt="image" src="https://github.com/user-attachments/assets/d2df2f42-8966-4d7b-a0a3-b2f3d2be9670" />

Kuchie keeps your library, history and downloads on your device. Import [your own comics, books and documents](docs/files.md) from Files, add Kuchie extension repositories, or add any [Mihon extension store](docs/local-extensions.md#mihon-extension-stores).

If you run a [Suwayomi](https://github.com/Suwayomi/Suwayomi-Server) server, **Sync** keeps it and your device alike: library, progress, bookmarks and more, with downloads stored on the server. Kuchie still works fully without it. See [Sync with Suwayomi](docs/sync.md).

## Features

- **Reader**: paged (right-to-left, left-to-right, vertical) and continuous webtoon modes, chapter-to-chapter reading, zoom and page actions.
- **Your own files**: CBZ, CBR, CB7, CBT, image folders, PDF, EPUB, MOBI, FB2, DOCX, ODT, RTF, HTML, Markdown and TXT, imported from Files or opened from another app. See [docs/files.md](docs/files.md).
- **Translate pages**: the text of manga, manhwa, manhua and comics is written over the page in your language, in its own speech bubble. Pick the translator in **More → Translation**: Apple Translation on the device (iOS 18+, nothing leaves the iPhone), **Google Cloud** Vision and Translation, or **AI Translate** (Gemini, ChatGPT, Claude, DeepSeek, OpenRouter, Groq and any OpenAI-compatible service). Google Cloud and AI Translate use your own API key, kept in the keychain.
- **Library**: categories, filters, sorting, unread badges, search, duplicate finder, ratings, notes and tags.
- **Updates and history**, with resume-where-you-left-off.
- **Offline**: save chapters to the device, with download progress in Live Activities and the Dynamic Island.
- **Sync with Suwayomi**: two-way sync of library, categories, progress, history, bookmarks, ratings, tags, notes and reader settings; downloads on the server; reading through the server; trackers through the server. See [docs/sync.md](docs/sync.md).
- **Extensions**: Mihon stores (Keiyoushi, Suwayomi, Yūzōnō and others), Kuchie repositories, and imported packages. Every APK is checked against its store's signing key before it runs; see [how Kuchie decides an APK is safe](docs/local-extensions.md#how-kuchie-decides-an-apk-is-safe).
- **Appearance**: themes, pure black, Liquid Glass, alternate Home Screen icons, and about 40 languages.

### On Android

The same app, with Android's own parts where the system has them:

- Material 3 Expressive controls. Kuchie's colours are the default; **Settings → Appearance → Material You** takes them from the wallpaper.
- Mihon extensions run as they do in Mihon, without an embedded JVM. They live inside Kuchie and are not installed as apps.
- Downloads continue after you leave, with their progress in a notification (a live update on Android 16).
- Pages in Latin, Japanese, Korean and Chinese letters are read and translated on the device with Google's ML Kit. ML Kit downloads a language when it is first needed, and reports to Google how well it runs, never your pages. Google Cloud and AI Translate work as on iPhone.
- On a phone with little memory Kuchie keeps fewer pictures decoded and uses simpler transitions.
- Clean translation redraws art behind text with the same two models, run with ONNX Runtime.

## Install

Kuchie is on the [Releases](https://github.com/kuchie-app/Kuchie/releases) page, with a `.sha256` file next to each download to check it against.

**iPhone and iPad** (iOS 15 or later): an unsigned IPA.

1. Download `Kuchie-vX.Y.Z-unsigned.ipa`.
2. Sign and install it with your own Apple ID or developer team, for example with [AltStore](https://altstore.io), [SideStore](https://sidestore.io) or Xcode.

Liquid Glass controls need iOS 26; earlier versions use the standard controls.

**Android** (7 or later, 64-bit ARM, as in almost every recent phone): a signed APK.

1. Download `Kuchie-vX.Y.Z-arm64-v8a.apk` on the phone and open it.
2. Allow your browser or file manager to install apps when Android asks.

Updates install over the old version and keep your library. For another processor, [build it from source](#android).

## Getting started

1. Open Kuchie and tap **Start here**, then **Library → ⋯ → Import files**, or **Browse → Extensions → Extension stores → +** to add a store link. Details are in [Local extensions](docs/local-extensions.md).
2. Have a Suwayomi server? Pick **Add a server** instead, or later go to **More → Sync**, and enter its address (for example `http://192.168.1.10:4567`) or tap **Search my network**. No-auth, basic and UI-login servers work. See [Sync with Suwayomi](docs/sync.md).

Kuchie uses the bundle ID `app.kuchie.reader` with its own settings, credentials and offline files.

## Build from source

Requirements: macOS with Xcode 26 or newer (27.1 for the iPhone Duo layout), the Flutter version pinned in [`.fvmrc`](.fvmrc), and an iOS simulator or device. Flutter resolves the native plugins through Swift Package Manager.

```sh
tool/bootstrap                                   # pub get + code generation
flutter build ios --simulator --debug --no-codesign
flutter run -d <simulator-id>
```

For a physical iPhone, open `ios/Runner.xcworkspace`, pick a signing team for **Runner** and **DownloadLiveActivity**, and use bundle IDs registered to that team (the extension uses the app's bundle ID plus `.DownloadLiveActivity`).

To run Mihon APK extensions on a device, prepare the embedded OpenJDK runtime first (needs JDK 21):

```sh
ios/MihonRuntime/prepare.sh
flutter build ios
```

Builds without the runtime still support Kuchie repositories, file imports and Sync with a Suwayomi server. See [the runtime notes](ios/MihonRuntime/README.md) before distributing a build that includes it.

### Android

Requirements: JDK 17 or newer and the Android SDK with platform 36, build tools 36 and the NDK version Flutter asks for.

```sh
tool/bootstrap
flutter build apk --release --split-per-abi      # one APK per processor, about 100 MB
flutter build appbundle --release                # for a store
```

Release builds are signed with the key named in `android/key.properties` (`storeFile`, `storePassword`, `keyAlias`, `keyPassword`; never commit it). Without that file they are signed with the debug key, for testing only: an update must have the same key as the app it replaces.

### Release configuration

Release links default to this repository. A fork can point them elsewhere with `--dart-define`:

| Define | Default |
| --- | --- |
| `KUCHIE_PROJECT_URL` | `https://github.com/kuchie-app/Kuchie` |
| `KUCHIE_RELEASES_URL` | `https://github.com/kuchie-app/Kuchie/releases` |
| `KUCHIE_RELEASE_API_URL` | `https://api.github.com/repos/kuchie-app/Kuchie/releases/latest` |
| `KUCHIE_PRIVACY_URL`, `KUCHIE_TRANSLATIONS_URL` | not set (the links are hidden) |

The update check reads GitHub's `tag_name` (`vX.Y.Z`) and `html_url` fields.

## Project layout

| Path | Responsibility |
| --- | --- |
| `lib/src/features/` | Account, Library, Reader, Browse, Downloads, Local Collection, Tracking and Settings. Feature data access and UI live in their respective folders. |
| `lib/src/graphql/` and `lib/src/routes/` | Shared server schema and app navigation. Generated Dart code is rebuilt by `tool/bootstrap`. |
| `lib/src/widgets/` | Shared UI and native platform-view adapters. |
| `ios/Runner/`, `ios/Shared/`, `ios/DownloadLiveActivity/` | iOS bridges, shared ActivityKit types and the widget extension. |
| `android/app/` | Android bridges: downloads and their notification, the reading widget, page translation and cleaning, sign-in, and device features. |
| `android/extensions/` | The Mihon source API and the runtime that loads extension APKs on Android. |
| `ios/MihonRuntime/` | Build and embedding scripts for the optional Local APK runtime. |
| `assets/kuchie/`, `assets/icons/`, `ios/Runner/Assets.xcassets/` | Kiri scenes, in-app artwork and Home Screen icons. |
| `design/kiri/` and `design/icons/` | Editable animation and icon sources. |
| `test/`, `ios/ReaderGestureTests/`, `tool/qa/` | Dart tests, Reader touch tests and disposable QA fixtures. |
| `docs/` | User and developer documentation. |

Data, domain and controller code must not import `presentation/`; `test/architecture/layer_boundaries_test.dart` enforces this. Providers that data code reads, such as the server address, port, credentials and timeouts, live in `lib/src/features/settings/data/server_connection/`. Startup preference upgrades are listed in order in `lib/src/features/settings/data/preference_migrations.dart`.

## Testing

```sh
flutter analyze
flutter test
```

QA fixtures that need no personal accounts:

- **Server**: `python3 tool/qa/server.py --jar /path/to/Suwayomi-Server.jar`, then connect the simulator to `http://127.0.0.1:14567`.
- **Local**: `python3 tool/qa/local_source.py`, then add `http://127.0.0.1:14568/index.json` as an extension store ([details](docs/local-extensions.md#try-the-sample)).
- **APK extensions in the simulator**: `tool/qa/run_simulator_local.sh` starts the extension runtime on the Mac and launches the app connected to it.
- **APK extensions on Android**: `tool/qa/android_extension/build.sh <directory>` builds a small extension and its store; the script's header says how to serve them.
- **Page cleaner on Android**: `cd android && ./gradlew :app:testDebugUnitTest` compares it with the result of the iPhone's cleaner.
- **Reader gestures**: see [Reader XCUITest](ios/ReaderGestureTests/README.md).

## Continuous integration and releases

- [`ci.yml`](.github/workflows/ci.yml) runs code generation, `flutter analyze` and `flutter test` on Linux, and builds the app for the simulator and for iPhone (release, unsigned) on macOS, for every push to `main` and every pull request.
- [`release.yml`](.github/workflows/release.yml) runs when a `v*` tag is pushed. It checks that the tag matches `pubspec.yaml`, builds an unsigned IPA and a signed arm64 APK, and attaches them with their SHA-256 to the GitHub release. The APK needs the signing key as repository secrets, named at the top of the file; without them only the IPA is attached.

To cut a release, bump `version:` in `pubspec.yaml`, merge to `main`, then:

```sh
git tag v1.0.0 && git push origin v1.0.0
```

## Known limitations

- **Mihon APK extensions** run in an embedded JVM on iPhone. It was tested against 80 public stores and 211 random extensions, with Suwayomi-Server as a reference: every failure left is one the extension, its site or its store has elsewhere too (dead sites, corrupt APKs, extensions built for Mihon forks). See the [compatibility report](docs/extension-compatibility.md).
- Some extensions apply a changed setting only after Kuchie restarts, as in Mihon.
- Apple Translation needs iOS 18 and does not run in the iOS Simulator. On earlier iOS versions, translate pages with Google Cloud or AI Translate.

## Contributing

Issues and pull requests are welcome. Run `flutter analyze` and `flutter test` before opening a pull request; CI runs the same checks plus the iOS and Android builds.

## Credits

Kuchie stands on the work of these projects and their contributors:

- [Suwayomi-Tsumiru](https://github.com/Suwayomi/Suwayomi-Tsumiru): the Flutter client Kuchie is based on (MPL-2.0), and [Suwayomi-Server](https://github.com/Suwayomi/Suwayomi-Server), which Kuchie syncs with.
- [Mihon](https://github.com/mihonapp/mihon) and the Tachiyomi community: the extension store formats, the extension API and the signing-key trust model Kuchie follows.
- [Keiyoushi](https://github.com/keiyoushi/extensions), [Yūzōnō](https://github.com/yuzono) and the other extension store maintainers.
- [M-Extension-Server](https://github.com/kodjodevf/M-Extension-Server) by kodjodevf and [1Selxo's iOS runtime fork](https://github.com/1Selxo/M-Extension-Server), which Kuchie embeds with the patches in `ios/MihonRuntime/patches/`.
- [Mangayomi](https://github.com/kodjodevf/mangayomi): Kuchie's remote WebView bridge for Cloudflare challenges is adapted from Mangayomi's (Apache-2.0).
- [flutter_inappwebview](https://github.com/pichillilorenzo/flutter_inappwebview) for the headless WebViews.
- [OpenJDK](https://openjdk.org) (Zero interpreter) for the iPhone's extension runtime.
- [Flutter](https://flutter.dev) and the open-source packages listed in [`pubspec.yaml`](pubspec.yaml).
- The translators of Suwayomi-Tsumiru and Kuchie; their notices are in [`assets/licenses/`](assets/licenses/).
- Kiri, the Kuchie mark and the app icons from the Kuchie design work in [`design/`](design/).

## License

Kuchie is licensed under the [Mozilla Public License 2.0](LICENSE). See [NOTICE](NOTICE.md) for source and asset attribution, and the third-party licenses in [`assets/licenses/`](assets/licenses/), [`third_party/`](third_party/) and [`ios/MihonRuntime/THIRD_PARTY_NOTICES.md`](ios/MihonRuntime/THIRD_PARTY_NOTICES.md).
