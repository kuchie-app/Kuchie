#!/usr/bin/env python3
"""Serve synthetic extension and manga files for Kuchie's Local mode QA."""

import argparse
from functools import lru_cache
from hashlib import sha256
from http import HTTPStatus
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import re
import time
from urllib.parse import urlsplit
import zipfile

from server import png_chunk, test_page
import struct
import zlib


PORT = 14568
PAGE_COUNT = 18
SOURCE_ID = "qa.lantern"
SOURCE_NAME = "QA Lantern Source"
REPO_NAME = "QA Local Repository"
SERIES = {
    "lantern-station": ("QA Lantern Station", (36, 89, 133)),
    "night-ferry": ("QA Night Ferry", (66, 111, 76)),
    "paper-signal": ("QA Paper Signal", (159, 73, 46)),
    "reader-benchmark": ("QA Reader Benchmark", (87, 60, 111)),
}
CHAPTERS = ("chapter-01", "chapter-02")
# --pages-dir: PNGs named page-NN.png that replace the drawn pages of
# "QA Paper Signal", for testing real-looking pages (page translation).
PAGES_DIR = None
PAGE_PATH = re.compile(r"/series/([^/]+)/([^/]+)/page-(\d{2})\.png")
# --benchmark-pages: "QA Reader Benchmark" gets a chapter of this many pages,
# each its own size (manga, spreads, tall webtoon strips, short strips), with
# English lines in a speech box so page translation has text to read.
BENCH_SERIES = "reader-benchmark"
BENCH_CHAPTER = "chapter-bench"
BENCH_PAGES = 0
BENCH_PATH = re.compile(r"/series/reader-benchmark/chapter-bench/page-(\d+)\.png")
FONT = {
    "A": "01110100011000111111100011000110001", "B": "11110100011111010001100011000111110",
    "C": "01110100011000010000100001000101110", "D": "11110100011000110001100011000111110",
    "E": "11111100001111010000100001000011111", "F": "11111100001111010000100001000010000",
    "G": "01110100011000010111100011000101111", "H": "10001100011111110001100011000110001",
    "I": "01110001000010000100001000010001110", "K": "10001100101110010010100101000110001",
    "L": "10000100001000010000100001000011111", "M": "10001110111010110001100011000110001",
    "N": "10001110011010110011100011000110001", "O": "01110100011000110001100011000101110",
    "P": "11110100011111010000100001000010000", "R": "11110100011111010100100101000110001",
    "S": "01111100000111000001000011000101110", "T": "11111001000010000100001000010000100",
    "U": "10001100011000110001100011000101110", "W": "10001100011000110101101011101110001",
    "Y": "10001100010101000100001000010000100", "!": "00100001000010000100000000000000100",
    "?": "01110100010000100010001000000000100", " ": "0" * 35,
    "V": "10001100011000110001100010101000100", "0": "01110100011001110101110011000101110",
    "1": "00100011000010000100001000010001110", "2": "01110100010000100010001000100011111",
    "3": "11110000010000101110000010000111110", "4": "00010001100101010010111110001000010",
    "5": "11111100001111000001000011000101110", "6": "00110010001000011110100011000101110",
    "7": "11111000010001000100010000100001000", "8": "01110100011000101110100011000101110",
    "9": "01110100011000101111000010001001100",
}
LINES = (
    ("WHERE ARE YOU GOING", "THE TRAIN LEFT"),
    ("I WILL FIND HIM", "NO MATTER WHAT"),
    ("DID YOU HEAR THAT", "SOMEONE IS HERE"),
    ("WE HAVE NO TIME", "RUN NOW!"),
)


def bench_size(page):
    """Each page its own size, as real chapters mix them."""
    seed = (page * 2654435761) % 1000
    kind = page % 9
    if kind in (0, 3, 6):
        return 800, 1150 + seed % 120  # a manga page
    if kind == 1:
        return 720, 1800 + seed * 2  # a tall webtoon strip
    if kind == 2:
        return 1600, 1100  # a double spread
    if kind == 4:
        return 720, 280 + seed // 3  # a short strip
    if kind == 5:
        return 420, 640  # a small scan
    if kind == 7:
        return 1080, 720 + seed // 5  # wider than tall
    return 900 + seed // 10, 1300  # an odd width


def bench_png(page):
    width, height = bench_size(page)
    paper, ink = b"\xf4\xee\xdf", b"\x17\x1c\x27"
    shade = bytes(((page * 37) % 160 + 60, (page * 71) % 160 + 60, (page * 13) % 160 + 60))
    scale = max(3, width // 160)
    top, left = max(16, height // 10), max(16, width // 12)
    text_rows = {}
    for line_no, text in enumerate(LINES[page % len(LINES)] + (f"PAGE {page}",)):
        text = "".join(ch if ch in FONT else " " for ch in text.upper())
        for fy in range(7):
            row = bytearray()
            for ch in text:
                bits = FONT[ch][fy * 5:fy * 5 + 5]
                for bit in bits + "0":
                    row += (ink if bit == "1" else paper) * scale
            for sy in range(scale):
                text_rows[top + line_no * 9 * scale + fy * scale + sy] = bytes(row)
    box_bottom = top + 27 * scale
    rows = []
    for y in range(height):
        if top - scale <= y < box_bottom and y in text_rows:
            line = paper * left + text_rows[y]
        elif top - scale <= y < box_bottom:
            line = paper * left
        else:
            # Panels with gutters, so pages look apart while scrolling.
            gutter = (y - box_bottom) % 360 < 14
            line = paper * width if gutter else (
                paper * (left // 2) + ink * 6 + shade * (width - left - 12) + ink * 6
            )
        line = line[: width * 3]
        rows.append(b"\0" + line + paper * (width - len(line) // 3))
    header = struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0)
    return (
        b"\x89PNG\r\n\x1a\n"
        + png_chunk(b"IHDR", header)
        + png_chunk(b"IDAT", zlib.compress(b"".join(rows), 6))
        + png_chunk(b"IEND", b"")
    )


def encode(payload):
    return json.dumps(payload, separators=(",", ":"), ensure_ascii=False).encode()


def package(port):
    return encode({
        "format": "kuchie.extension.v1",
        "id": SOURCE_ID,
        "name": SOURCE_NAME,
        "version": "1.0.0",
        "language": "en",
        "catalog": f"http://127.0.0.1:{port}/catalog.json",
    })


def feeds(port):
    package_bytes = package(port)
    paths = {
        "/index.json": encode({
            "format": "kuchie.repository.v1",
            "name": REPO_NAME,
            "extensions": [{
                "id": SOURCE_ID,
                "name": SOURCE_NAME,
                "version": "1.0.0",
                "language": "en",
                "url": "extension.json",
                "sha256": sha256(package_bytes).hexdigest(),
            }],
        }),
        "/extension.json": package_bytes,
        "/catalog.json": encode({
            "manga": [
                {
                    "id": key,
                    "title": title,
                    "description": "Synthetic manga for testing Kuchie Local.",
                    "cover": f"/series/{key}/chapter-01/page-01.png",
                    "chapters": f"/series/{key}/chapters.json",
                }
                for key, (title, _) in SERIES.items()
            ],
        }),
    }
    for series in SERIES:
        bench = BENCH_PAGES and series == BENCH_SERIES
        paths[f"/series/{series}/chapters.json"] = encode({
            "chapters": [
                {"id": chapter, "title": f"Chapter {number:02}", "pages": f"{chapter}/pages.json"}
                for number, chapter in enumerate(CHAPTERS, 1)
            ] + ([{
                "id": BENCH_CHAPTER,
                "title": f"Benchmark ({BENCH_PAGES} pages)",
                "pages": f"{BENCH_CHAPTER}/pages.json",
            }] if bench else []),
        })
        if bench:
            paths[f"/series/{series}/{BENCH_CHAPTER}/pages.json"] = encode({
                "pages": [f"page-{number}.png" for number in range(1, BENCH_PAGES + 1)],
            })
        for chapter in CHAPTERS:
            paths[f"/series/{series}/{chapter}/pages.json"] = encode({
                "pages": [f"page-{number:02}.png" for number in range(1, PAGE_COUNT + 1)],
            })
    return paths


@lru_cache(maxsize=len(SERIES) * len(CHAPTERS) * PAGE_COUNT)
def page_png(series, chapter, page):
    if PAGES_DIR and series == "paper-signal":
        override = PAGES_DIR / f"page-{page:02}.png"
        if override.is_file():
            return override.read_bytes()
    return test_page(CHAPTERS.index(chapter) + 1, page, SERIES[series][1])


@lru_cache(maxsize=256)
def bench_page(page):
    return bench_png(page)


def export_cbz(destination):
    destination.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(destination, "w") as archive:
        for page in range(1, PAGE_COUNT + 1):
            archive.writestr(f"page-{page:02}.png", page_png("lantern-station", "chapter-01", page))


def start_server(port, delay):
    documents = feeds(port)

    class Handler(BaseHTTPRequestHandler):
        def do_GET(self):
            path = urlsplit(self.path).path
            content = documents.get(path)
            content_type = "application/json"
            if content is None and BENCH_PAGES and (match := BENCH_PATH.fullmatch(path)):
                if 1 <= int(match.group(1)) <= BENCH_PAGES:
                    if delay:
                        time.sleep(delay)
                    content = bench_page(int(match.group(1)))
                    content_type = "image/png"
            if content is None and (match := PAGE_PATH.fullmatch(path)):
                series, chapter, page = match.groups()
                if series in SERIES and chapter in CHAPTERS and 1 <= int(page) <= PAGE_COUNT:
                    if delay:
                        time.sleep(delay)
                    content = page_png(series, chapter, int(page))
                    content_type = "image/png"
            if content is None:
                self.send_error(HTTPStatus.NOT_FOUND)
                return
            self.send_response(HTTPStatus.OK)
            self.send_header("Content-Type", content_type)
            self.send_header("Content-Length", str(len(content)))
            self.end_headers()
            try:
                self.wfile.write(content)
            except (BrokenPipeError, ConnectionResetError):
                pass

    with ThreadingHTTPServer(("127.0.0.1", port), Handler) as httpd:
        print(f"Extension repository: http://127.0.0.1:{port}/index.json", flush=True)
        print(f"Extension package:    http://127.0.0.1:{port}/extension.json", flush=True)
        try:
            httpd.serve_forever()
        except KeyboardInterrupt:
            pass


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--port", type=int, default=PORT)
    parser.add_argument("--delay", type=float, default=0, help="Seconds to delay every image response.")
    parser.add_argument("--export-cbz", type=Path, help="Export a sample CBZ archive.")
    parser.add_argument("--export-extension", type=Path, help="Export a package for the same port.")
    parser.add_argument("--export-only", action="store_true", help="Export files and exit.")
    parser.add_argument("--pages-dir", type=Path, help="page-NN.png files that replace QA Paper Signal's pages.")
    parser.add_argument("--benchmark-pages", type=int, default=0,
                        help="Add a chapter of this many pages, each its own size, to QA Reader Benchmark.")
    args = parser.parse_args()
    global PAGES_DIR, BENCH_PAGES
    PAGES_DIR = args.pages_dir
    BENCH_PAGES = max(0, min(args.benchmark_pages, 20000))
    if not 1 <= args.port <= 65535:
        parser.error("port must be between 1 and 65535")
    if not 0 <= args.delay <= 30:
        parser.error("delay must be between 0 and 30 seconds")
    if args.export_only and not (args.export_cbz or args.export_extension):
        parser.error("--export-only needs an export path")
    if args.export_cbz:
        export_cbz(args.export_cbz)
        print(f"Sample CBZ: {args.export_cbz}", flush=True)
    if args.export_extension:
        args.export_extension.parent.mkdir(parents=True, exist_ok=True)
        args.export_extension.write_bytes(package(args.port))
        print(f"Sample extension: {args.export_extension}", flush=True)
    if not args.export_only:
        start_server(args.port, args.delay)


if __name__ == "__main__":
    main()
