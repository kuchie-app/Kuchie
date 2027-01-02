#!/usr/bin/env python3
"""Announces a published GitHub release in Discord, through channel webhooks.

    gh api repos/OWNER/REPO/releases/tags/v1.2.3 | announce_release.py --dry-run

Reads the release as JSON on stdin. Without --dry-run it posts to every address in
DISCORD_RELEASE_WEBHOOK, one per channel with a space or a new line between them. They
are secret: whoever has one can post in its channel too.
"""

import argparse
import json
import os
import re
import sys
import urllib.error
import urllib.request

# Discord refuses longer messages.
MAX_LENGTH = 2000

# Longer notes are shortened to about this, so the message stays readable.
NOTES_LENGTH = 1000

DOWNLOADS = ((".apk", "Android (APK)"), (".ipa", "iPhone and iPad (IPA)"))

# Said in the message itself, or only of use on GitHub.
SKIPPED_PARTS = re.compile(r"install|download|checksum|full changelog", re.I)

WEBHOOK = re.compile(
    r"https://((ptb|canary)\.)?discord(app)?\.com/api/(v\d+/)?webhooks/\d+/[\w-]+"
)


def read_notes(body):
    """Splits release notes into the opening line and (heading, points) parts."""
    intro = ""
    parts = []
    for line in re.sub(r"<!--.*?-->", "", body or "", flags=re.S).splitlines():
        heading = re.match(r"#+\s+(.+)", line)
        point = re.match(r"[-*]\s+(.+)", line)
        if heading:
            parts.append((heading[1].strip(), []))
        elif point:
            if not parts:
                parts.append(("", []))
            parts[-1][1].append(point[1].strip())
        elif line.strip() and not intro and not parts:
            if not SKIPPED_PARTS.search(line):
                intro = line.strip()
    return intro, [p for p in parts if p[1] and not SKIPPED_PARTS.search(p[0])]


def first_sentence(text):
    return re.split(r"(?<=[.!?])\s+(?=[A-Z\"])", text, maxsplit=1)[0]


def whole(parts, shorten=lambda text: text):
    blocks = []
    for heading, points in parts:
        lines = [f"**{heading}**"] if heading else []
        blocks.append("\n".join(lines + [f"- {shorten(p)}" for p in points]))
    return "\n\n".join(blocks)


def highlights(parts):
    return "\n".join(
        f"- **{heading}:** {first_sentence(points[0])}"
        if heading
        else f"- {first_sentence(points[0])}"
        for heading, points in parts
    )


def fitted_notes(parts):
    """All points if they fit, else their first sentences, else one per part."""
    for notes in (whole(parts), whole(parts, first_sentence), highlights(parts)):
        if len(notes) <= NOTES_LENGTH:
            return notes
    lines = notes.splitlines()
    while lines and len("\n".join(lines)) > NOTES_LENGTH:
        lines.pop()
    return "\n".join(lines)


def message(release):
    intro, parts = read_notes(release["body"])
    links = [
        f"[{label}](<{asset['browser_download_url']}>)"
        for ending, label in DOWNLOADS
        for asset in release["assets"]
        if asset["name"].endswith(ending)
    ]
    blocks = [
        f"# {release['name'] or release['tag_name']} is out 🎉",
        intro[:300],
        fitted_notes(parts),
        "\n".join(
            [f"**Download:** {' · '.join(links)}"] * bool(links)
            + [f"**All changes:** <{release['html_url']}>"]
        ),
        "Updating? Install it over your current version and don't delete the app"
        " first, so you keep your library.",
    ]
    return "\n\n".join(block for block in blocks if block)[:MAX_LENGTH]


def post(url, text):
    """Sends the text and returns why Discord refused it, or None."""
    request = urllib.request.Request(
        f"{url}?wait=true",
        # No release note can ping anyone.
        data=json.dumps({"content": text, "allowed_mentions": {"parse": []}}).encode(),
        headers={
            "Content-Type": "application/json",
            # Discord turns Python's own name away.
            "User-Agent": "KuchieRelease (https://kuchie.app, 1.0)",
        },
    )
    try:
        with urllib.request.urlopen(request, timeout=30):
            return None
    except urllib.error.HTTPError as error:
        return f"{error.code} {error.read(300).decode(errors='replace')}"
    except OSError as error:
        return str(error)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dry-run", action="store_true", help="only print it")
    dry_run = parser.parse_args().dry_run

    release = json.load(sys.stdin)
    if "tag_name" not in release:
        sys.exit("There is no published release with this tag, nothing sent.")
    if release["draft"] or release["prerelease"]:
        sys.exit(f"{release['tag_name']} is a draft or a pre-release, nothing sent.")
    text = message(release)
    print(text)
    if dry_run:
        return
    urls = list(dict.fromkeys(os.environ.get("DISCORD_RELEASE_WEBHOOK", "").split()))
    if not urls or not all(WEBHOOK.fullmatch(url) for url in urls):
        sys.exit("DISCORD_RELEASE_WEBHOOK is missing or not a Discord webhook address.")
    # A channel that refuses doesn't keep the others from getting it.
    failed = [
        f"Webhook {number} of {len(urls)} did not take the message: {reason}"
        for number, url in enumerate(urls, 1)
        if (reason := post(url, text))
    ]
    if failed:
        sys.exit("\n".join(failed))


if __name__ == "__main__":
    main()
