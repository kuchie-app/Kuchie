# kuchie_archive

Reads comic archives (ZIP, RAR, 7z, TAR) for Kuchie. `src/kuchie_archive.c`
is the only code of Kuchie's own; the rest is copied unchanged:

| Folder | From | Licence |
| --- | --- | --- |
| `src/libarchive` | libarchive 3.8.12, its readers only | BSD-2-Clause, `src/libarchive/COPYING` |
| `src/xz` | XZ Utils 5.8.5, liblzma's decoders only | 0BSD, `src/xz/COPYING.0BSD` |

`src/config/config.h` turns off everything that writes, encrypts or needs
another library. zlib is the system's. `hook/build.dart` compiles it all when
Flutter builds the app, so nothing is prebuilt.

To update a library, copy the same files from its new release and run
`flutter test test/src/features/local_collection/files`.
