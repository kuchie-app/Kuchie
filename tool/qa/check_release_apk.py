#!/usr/bin/env python3
"""Check that a release APK still lets extensions extend the libraries they share with Kuchie.

R8 sees no extension, so it may turn a class or method nothing in Kuchie extends into a final
one. Every extension that extends it then fails to load, in release builds only. This compares
the APK with the library jars Gradle downloaded. It also looks for the TLS 1.3 library that
Android 7 to 9 need to reach sources, and checks that every native library loads on phones
with 16 KB memory pages.

    tool/qa/check_release_apk.py build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
"""

import glob
import io
import os
from pathlib import Path
import re
import struct
import subprocess
import sys
import tempfile
import zipfile

SHARED = (
    "androidx/preference/", "app/cash/quickjs/", "com/squareup/zstd/", "kotlin/",
    "kotlinx/coroutines/", "kotlinx/serialization/", "nl/adaptivity/xmlutil/", "okhttp3/",
    "okio/", "org/jsoup/", "rx/", "uy/kohesive/injekt/",
)
PUBLIC, PRIVATE, PROTECTED, STATIC, FINAL = 0x1, 0x2, 0x4, 0x8, 0x10


def read_class(data):
    """The name and flags of a class, and the flags of its methods."""
    at = 10
    pool = {}
    count = struct.unpack_from(">H", data, 8)[0]
    index = 1
    sizes = {3: 4, 4: 4, 5: 8, 6: 8, 7: 2, 8: 2, 9: 4, 10: 4, 11: 4, 12: 4, 15: 3, 16: 2, 17: 4,
             18: 4, 19: 2, 20: 2}
    while index < count:
        tag = data[at]
        if tag == 1:
            size = struct.unpack_from(">H", data, at + 1)[0]
            pool[index] = data[at + 3:at + 3 + size].decode("utf-8", "replace")
            at += 3 + size
        else:
            if tag == 7:
                pool[index] = struct.unpack_from(">H", data, at + 1)[0]
            at += 1 + sizes[tag]
        index += 2 if tag in (5, 6) else 1
    flags, this, _, interfaces = struct.unpack_from(">4H", data, at)
    at += 8 + 2 * interfaces
    methods = {}
    for kind in ("field", "method"):
        members = struct.unpack_from(">H", data, at)[0]
        at += 2
        for _ in range(members):
            access, name, descriptor, attributes = struct.unpack_from(">4H", data, at)
            at += 8
            for _ in range(attributes):
                at += 6 + struct.unpack_from(">I", data, at + 2)[0]
            if kind == "method":
                methods[pool[name] + pool[descriptor]] = access
    return pool[pool[this]], flags, methods


def library_classes(cache):
    """Shared classes and methods that every downloaded version leaves open."""
    classes = {}
    for path in glob.glob(f"{cache}/modules-2/files-2.1/*/*/*/*/*.[ja]ar"):
        if path.endswith("-sources.jar"):
            continue
        with zipfile.ZipFile(path) as archive:
            if path.endswith(".aar"):
                if "classes.jar" not in archive.namelist():
                    continue
                archive = zipfile.ZipFile(io.BytesIO(archive.read("classes.jar")))
            for entry in archive.namelist():
                if not entry.startswith(SHARED) or not entry.endswith(".class"):
                    continue
                name, flags, methods = read_class(archive.read(entry))
                if not flags & PUBLIC or flags & FINAL:
                    classes[name] = None
                    continue
                visible = {
                    method for method, access in methods.items()
                    if access & (PUBLIC | PROTECTED) and not access & (STATIC | FINAL)
                    and not method.startswith("<")
                }
                known = classes.get(name, visible)
                classes[name] = None if known is None else known & visible
    return {name: methods for name, methods in classes.items() if methods is not None}


def apk_classes(apk):
    """Flags of the classes and methods in the APK, read with dexdump."""
    sdk = os.environ.get("ANDROID_HOME") or os.path.expanduser("~/Library/Android/sdk")
    dexdump = sorted(glob.glob(f"{sdk}/build-tools/*/dexdump"))[-1]
    classes = {}
    with tempfile.TemporaryDirectory() as folder, zipfile.ZipFile(apk) as archive:
        for entry in archive.namelist():
            if not re.fullmatch(r"classes\d*\.dex", entry):
                continue
            dex = Path(folder, entry)
            dex.write_bytes(archive.read(entry))
            dump = subprocess.run([dexdump, dex], capture_output=True, check=True).stdout
            current = method = None
            in_methods = False
            for line in dump.decode("utf-8", "replace").splitlines():
                if match := re.match(r"  Class descriptor  : 'L(.*);'", line):
                    current = classes[match[1]] = [0, {}]
                elif match := re.match(r"  Access flags      : 0x([0-9a-f]+)", line):
                    current[0] = int(match[1], 16)
                elif line.startswith(("  Static fields", "  Instance fields")):
                    in_methods = False
                elif line.startswith(("  Direct methods", "  Virtual methods")):
                    in_methods = True
                elif in_methods and (match := re.match(r"      name          : '(.*)'", line)):
                    method = match[1]
                elif in_methods and (match := re.match(r"      type          : '(.*)'", line)):
                    method += match[1]
                elif in_methods and (match := re.match(r"      access        : 0x([0-9a-f]+)", line)):
                    current[1][method] = int(match[1], 16)
    return classes


def page_problems(apk):
    """Native libraries that phones with 16 KB memory pages can't load."""
    problems = []
    with zipfile.ZipFile(apk) as archive, open(apk, "rb") as file:
        for entry in archive.infolist():
            if not re.fullmatch(r"lib/(arm64-v8a|x86_64)/.*\.so", entry.filename):
                continue
            data = archive.read(entry)
            at = struct.unpack_from("<Q", data, 32)[0]
            size, count = struct.unpack_from("<2H", data, 54)
            headers = [at + size * index for index in range(count)]
            load = [header for header in headers if struct.unpack_from("<I", data, header)[0] == 1]
            file.seek(entry.header_offset + 26)
            start = entry.header_offset + 30 + sum(struct.unpack("<2H", file.read(4)))
            stored = entry.compress_type == zipfile.ZIP_STORED
            if (any(struct.unpack_from("<Q", data, header + 48)[0] % 0x4000 for header in load)
                    or stored and start % 0x4000):
                problems.append(f"{entry.filename} does not fit 16 KB memory pages")
    return problems


def main():
    cache = os.path.join(os.environ.get("GRADLE_USER_HOME", os.path.expanduser("~/.gradle")), "caches")
    library = library_classes(cache)
    built = apk_classes(sys.argv[1])
    checked = 0
    problems = page_problems(sys.argv[1])
    for name, methods in sorted(library.items()):
        if name not in built:
            continue
        flags, now = built[name]
        checked += 1
        if flags & FINAL:
            problems.append(f"{name} is final")
        for method in sorted(methods):
            if now.get(method, 0) & FINAL:
                problems.append(f"{name}.{method} is final")
    with zipfile.ZipFile(sys.argv[1]) as archive:
        if not any(entry.endswith("/libconscrypt_jni.so") for entry in archive.namelist()):
            problems.append("TLS 1.3 for Android 7 to 9 (libconscrypt_jni.so) is missing")
    if "app/kuchie/extensions/ModernTls" not in built or "org/conscrypt/Conscrypt" not in built:
        problems.append("TLS 1.3 for Android 7 to 9 (Conscrypt) is missing")
    if checked < 500:
        sys.exit(f"Only {checked} shared classes found: wrong APK or empty Gradle cache.")
    if problems:
        print(*problems[:40], sep="\n")
        sys.exit(f"{len(problems)} problems: this APK would fail on some phones or with some extensions.")
    print(f"{checked} shared classes stay open for extensions, TLS 1.3 is there for Android 7 to 9, "
          "and native libraries fit 16 KB memory pages.")


if __name__ == "__main__":
    main()
