# Source and asset attribution

Kuchie starts from the modified iOS client based on [Suwayomi-Tsumiru](https://github.com/Suwayomi/Suwayomi-Tsumiru) at upstream revision `c01ad2562fbc124d4f63a49664c6e3018c14616c`. The Mozilla Public License 2.0 and the original copyright notices apply to the covered files. Translation notices are bundled in `assets/licenses/`. The vendored reader list has its own license in `third_party/scrollable_positioned_list/`.

Kiri, the Kuchie mark and the app icon variants come from the Kuchie design chat assets. The name, repository, bundle and release configuration are managed by Kuchie.

The server API still recognizes existing metadata such as `tsumiru_server_instance_id`, `tsumiru.hidden`, `tsumiru_isHidden`, `tsumiru_global_search_scope`, `tsumiru_customCover` and `TSUMIRU` for the historical server WebUI flavor. These wire values are kept so existing server libraries and settings continue to work.

`lib/src/features/local_collection/data/remote_webview/` and its tests are adapted from [Mangayomi](https://github.com/kodjodevf/mangayomi) (revision `bc0b410`), licensed under the Apache License 2.0 (`assets/licenses/Apache-2.0.txt`); each file names its origin and Kuchie's changes. The embedded extension runtime is built from [1Selxo/M-Extension-Server](https://github.com/1Selxo/M-Extension-Server) (MPL 2.0) with the patches in `ios/MihonRuntime/patches/`.

Clean page translation letters text with [Comic Neue](https://github.com/crozynski/comicneue) by Craig Rozynski (SIL Open Font License 1.1, `assets/licenses/comic-neue-OFL.txt`), and brushed titles with [Permanent Marker](https://github.com/googlefonts/permanentmarker) by Font Diner (Apache License 2.0, `assets/licenses/permanent-marker-Apache-2.0.txt`). It redraws art behind erased text with [MI-GAN](https://github.com/Picsart-AI-Research/MI-GAN) by Picsart AI Research (MIT, `assets/licenses/mi-gan-MIT.txt`), converted to Core ML, or with [LaMa manga](https://huggingface.co/mayocream/lama-manga) (MIT, based on [LaMa](https://github.com/advimman/lama), Apache License 2.0; `assets/licenses/lama-manga-MIT.txt`), converted to Core ML at 8 bits; the model the reader chooses is downloaded once.

`android/extensions/` contains the extension API of [Mihon](https://github.com/mihonapp/mihon) (packages `eu.kanade.tachiyomi`, `mihon` and `tachiyomi`), copyright 2015 Javier Tomás and 2024 Mihon Open Source Project, licensed under the Apache License 2.0 (`assets/licenses/Apache-2.0.txt`), with Kuchie's changes. It uses OkHttp, RxJava and QuickJS for Android (Apache License 2.0), Injekt and jsoup (MIT), and NanoHTTPD (BSD 3-Clause).

On Android, on-device page translation uses Google's ML Kit (text recognition, language identification and translation), under the [ML Kit terms](https://developers.google.com/ml-kit/terms).
