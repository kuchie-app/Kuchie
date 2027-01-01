# iOS extension runtime

The Local collection runs compatible Mihon manga APKs through M-Extension-Server. iPhone builds embed the OpenJDK Zero interpreter as a signed framework. The app starts it on the first request for an extension, opens a loopback listener on an OS-assigned port, and uses a per-process token to authorize API calls. The interpreter stays available for subsequent requests within the app session.

## Preparing an iPhone build

Install JDK 21 and Xcode, then run from the repository root.

```sh
ios/MihonRuntime/prepare.sh
flutter build ios
```

Use `JAVA_HOME` if JDK 21 is installed outside the standard macOS location. The setup script verifies the pinned archives by SHA-256 and prepares the app-local runtime. Xcode embeds the prepared files in iPhone builds and signs the framework when signing is enabled. Other iPhone builds can use the Server collection and local file imports with the runtime omitted.

OpenJDK Zero executes extension bytecode that users choose to download. Confirm Apple's applicable distribution rules before distributing a build with the runtime included. See [third-party notices](THIRD_PARTY_NOTICES.md) for the runtime sources and licenses.

## Kuchie additions

- `BytecodeOverlay` drops the image proxy's HTTP/1.1 pin: Cloudflare refuses a browser user agent over HTTP/1.1 (Danbooru's image server), and the extension's own requests already use HTTP/2.
- `DateNames.jar` gives the runtime month, weekday, AM/PM and era names in every language. The runtime image (OpenJDK Mobile 27-internal) has `java.base` only, which knows English names alone, so an extension that parses "Desember 1, 2026" (Indonesian MangaThemesia sites such as Komiktap) or "3 de junio de 2024" got no chapter date. `prepare.sh` has the full JDK it runs on write the names out (`locale/DateNamesExport.java`). `locale/src` serves them through the public locale SPI (`-Djava.locale.providers=CLDR,SPI`), so they do not depend on the runtime's internal classes or version.
- `BytecodeOverlay` keeps the server's allocation repair away from objects passed as a plain `Object`. A class the runtime lacks looked like a sibling of `Object` there, so `links.add(ExternalLink(...))` became `new Object` with the other class's constructor, and the JVM refused the whole class with a `VerifyError`. The server has the same fix from v1.0.10.2 on.
- `BytecodeOverlay` has extensions compress the files they keep with Deflate. The server's stand-in for the Zstandard library (`PortableZstd`) needs `sun.misc.Unsafe`, which `java.base` lacks. Extensions built with Keiyoushi's shared code keep the filters they read from the site in such a file, and list only what they kept, so genres and other filters from the site never appeared, and the site was asked again each time. Only the extension that wrote a file reads it; one left in Zstandard counts as damaged and is fetched again. Nothing reads responses from the network this way: Kuchie doesn't offer sites Zstandard. The check below fails if a new server JAR breaks this.
- `ExtensionRuntime` applies a `/dalvik` request's user agent before the extension loads, because an extension builds its headers once on load.

`ExtensionRuntime.java`, `DexJarCache.java`, `ConstructorRestorer.java`, `InvocationLanes.java`, `SourceApi.java` and `QuickJs.java` are compiled into `KuchieExtensionRuntime.jar` by `prepare.sh`:

- If iOS closed the loopback listener while Kuchie was suspended, the next start opens a new one; loaded extensions stay in memory.
- The listener waits with a timeout, though one that never comes. Without it, the JDK's `accept` tried the socket iOS had taken again and again, which kept a whole core busy after each return to Kuchie until an extension was used. `tool/qa/check_extension_runtime.sh` takes the sockets on a Mac and measures it.
- `DELETE /cookies` empties the cookie jar extensions share (Settings → Advanced → Clear cookies).
- `BytecodeOverlay.java` routes the loader's `PackageTools.dex2jar` call to `DexJarCache`, which restores R8's constructors before translating. The server keeps each converted JAR between launches (`extension-jars`); `DexJarCache` drops those when the runtime JARs' contents change (each entry's name, CRC and sizes, not the files' dates, which every build renews; the contents are read only on a launch where the dates changed) and keeps the 48 most recently used. Bump `DexJarCache.FORMAT` when the translation changes without the JARs changing.
- `InvocationLanes.java` gives a series' details and a chapter's pages (requests with `Kuchie-Lane: reading`) a lock of their own per extension. The server runs one request per extension at a time, so a chapter opened during a check for new chapters waited for the whole list. `BytecodeOverlay` routes `ExtensionInstanceCache` through it. It also makes extensions load in turns, one at a time with the 256 MB heap of 2 and 3 GB devices and two at a time otherwise, with details and pages requests first: the server loads every extension asked for at once, which during a Local update check meant eight conversions side by side.
- `SourceFrames.java` keeps what the server's repair passes read of each method, so a conversion analyses the extension's untouched code once instead of five times (`BytecodeOverlay.analyzeOnce`). With ASM's frame merge no longer calling an interpreter for values that are the same on both paths (`BytecodeOverlay.skipSameValues`), a conversion takes a third to half of the time in the iPhone's Java interpreter (MangaDex: 27.7 to 8.1 s of CPU time on a Mac). The converted classes are the same. To compare two versions of the conversion, run both with `-XX:+UnlockExperimentalVMOptions -XX:hashCode=2`: the server walks sets ordered by object address, so even one version gives different bytes from one run to the next.
- `ConstructorRestorer.java` puts back the constructors R8 strips from minified extensions before dex2jar runs. R8 replaces a constructor that only calls its parent's with a direct call to the parent's, which ART allows but dex2jar turns into creating the parent class. Extensions' filters then came out as the wrong class or an abstract one, and searching those sources failed (a `ClassCastException` or an `InstantiationError` in `getSearchManga`).
- `SourceApi.java` holds the methods of extensions-lib 1.5 that the server's classes lack: `ConfigurableSource.getSourcePreferences()`, `HttpSource.generateId()`, `AppInfo.getSupportedImageMimeTypes()` and `rateLimitHost()` for an address given as text. An extension that called one failed with a `NoSuchMethodError`. `BytecodeOverlay` adds them to the server's classes, so the server JAR stays as published; it stops the build when a new server JAR brings its own.
- `QuickJs.java` takes the place of the server's `app.cash.quickjs.QuickJs` (this JAR comes first on the class path), which failed on every script: it cut its result marker at the wrong place, took a single expression only, answered a second call with the first result and hid JavaScript errors. It runs on the same engine and gives what QuickJs gives on Android: whole scripts, values of the same Java types, errors as a `QuickJsException`, and `set` for calling Java objects. One difference stays: a top-level `let` or `const` is gone in the next `evaluate` on the same instance, `var` and functions are kept. `tool/qa/check_extension_runtime.sh` compiles these classes against the server JAR and checks all that; CI runs it.

- `model/` holds `SChapter.ContentAccess` from tachiyomix 1.7. The JVM looks it up when it verifies the class that lists chapters, so without it every extension built with Keiyoushi's shared code from December 2026 failed there. The other new types (`SManga.Rating`, `Stats`, `ExternalLink`, `ExtraInfo`, `SChapter.Stats`) are never looked up and are left out.

The 1.7 members themselves (`SManga.rating`, `SChapter.contentAccess` and so on) are left out on purpose. Extensions check for each one, and write what the app lacks as text: rating, counts, other titles and links in the description, a lock before the chapter's name. With the member present they stop, and Kuchie shows none of them elsewhere yet. Server v1.0.10.2 and later add these members, so moving to it needs Kuchie to show them first.

`tool/qa/check_extension_conversion.sh` checks all of this, and the JVM memory options in `MihonRuntimeBridge.mm`; CI runs it. Give it APK files to check real extensions, for example before moving to a new server JAR.

The app sends a `User-Agent` header with every `/dalvik` request (Settings → Advanced → User agent), which the runtime makes the extensions' default, and forwards the WebView's cookies for the source's site with `Cookie` and `Source-Base-Url`.

## Server JAR

`fetch_server.sh` downloads `MExtensionServer-ios.jar` from this repository's `ios-runtime-v18` release and checks its SHA-256. It is built from [1Selxo/M-Extension-Server@0f17e34](https://github.com/1Selxo/M-Extension-Server/tree/0f17e3498a7ff471866dc32354050dd5ea1d7785) (v1.0.10.0, which adds the extensions-lib 1.6 models such as `SManga.ContentRating`) with the patches in `patches/`:

- `0001-keep-extension-user-agent.patch`: the default user-agent only fills in a missing header, as in Mihon, so extensions that set their own (MangaDex) are not rejected.
- `0002-detached-view-has-no-parent.patch`: `View.getParent()` returns `null`, as for a detached view on Android, instead of throwing; Turnstile solvers check it.
- `0003-bitmap-webp-and-pixel-access.patch`: `BitmapFactory` falls back to the pure-Java WebP reader when the native one cannot load (always on iOS), and `Bitmap` gains `setPixel` and `isRecycled` and checks `getPixel`'s bounds, so extensions that descramble pages work.

To rebuild it with JDK 21:

```sh
git clone https://github.com/1Selxo/M-Extension-Server && cd M-Extension-Server
git checkout 0f17e3498a7ff471866dc32354050dd5ea1d7785
git apply /path/to/Kuchie/ios/MihonRuntime/patches/*.patch
./AndroidCompat/getAndroid.sh
./gradlew :server:test :server:shadowJar -PiosRuntime=true
```

## Simulator development

The pinned OpenJDK package has only an arm64 iPhone slice, so Simulator builds run the same Java extension bridge on Mac loopback. Install JDK 21 (`brew install openjdk@21`) and build a Debug Simulator app as usual: the Xcode build phase calls `tool/qa/ensure_simulator_runtime.sh`, which starts the bridge on port 14569 (or restarts it when its sources changed) and writes the port and token to `~/development/kuchie-qa-extension-runtime`. The Debug app reads them from there, so no launch environment is needed. Without JDK 21 the build prints a warning and Simulator extensions stay unavailable.

Launch environment variables still take precedence, for UI tests or a second host:

```sh
SIMCTL_CHILD_KUCHIE_QA_EXTENSION_RUNTIME_PORT=14569 \
SIMCTL_CHILD_KUCHIE_QA_EXTENSION_RUNTIME_TOKEN="$(cat ~/development/kuchie-qa-extension-runtime/runtime.token)" \
  xcrun simctl launch booted app.kuchie.reader
```

For a UI test, provide the same port and token in `XCUIApplication.launchEnvironment` without the `SIMCTL_CHILD_` prefix. Simulator access to the Mac host is compiled into Debug only.
