#!/bin/sh
set -eu

destination="$1"
# Built with -PiosRuntime=true and JDK 21 from 1Selxo/M-Extension-Server@0f17e34
# (v1.0.10.0, with the extensions-lib 1.6 models) plus patches/. See README.md.
server_url='https://github.com/kuchie-app/Kuchie/releases/download/ios-runtime-v18/MExtensionServer-ios.jar'
expected='195bbd9d3852655385c89c6faddc7015bdb64f81445beaf53ab8d54f3ff772ab'

verify() {
  [ -f "$1" ] && [ "$(shasum -a 256 "$1" | cut -d ' ' -f 1)" = "$expected" ]
}

if ! verify "$destination"; then
  temporary="$(mktemp "$(dirname -- "$destination")/.server-jar.XXXXXX")"
  trap 'rm -f "$temporary"' EXIT
  curl --fail --location --retry 3 --output "$temporary" "$server_url"
  if ! verify "$temporary"; then
    echo 'M-Extension-Server archive checksum mismatch' >&2
    exit 1
  fi
  mv "$temporary" "$destination"
fi
