#!/bin/sh
# Builds the iPhone extension runtime's own classes as prepare.sh does and
# checks that the JVM accepts converted extensions, with the memory options
# the app starts it with. Needs JDK 21.
#
#   tool/qa/check_extension_conversion.sh              a class made for the check
#   tool/qa/check_extension_conversion.sh some.apk...  these extensions
#
# KUCHIE_EXTENSION_ARCHIVES names the folder that keeps the server JAR.
set -eu

root_dir="$(CDPATH='' cd -- "$(dirname -- "$0")/../.." && pwd)"
source_dir="$root_dir/ios/MihonRuntime"
bridge="$root_dir/ios/Runner/MihonRuntimeBridge.mm"
archives="${KUCHIE_EXTENSION_ARCHIVES:-$source_dir/.archives}"
java_home="${JAVA_HOME:-}"
[ -n "$java_home" ] || java_home="$(/usr/libexec/java_home -v 21)"

mkdir -p "$archives"
work="$(mktemp -d "${TMPDIR:-/tmp}/kuchie-conversion-check.XXXXXX")"
trap 'rm -rf "$work"' EXIT
server_jar="$archives/MExtensionServer-ios.jar"
"$source_dir/fetch_server.sh" "$server_jar"

"$java_home/bin/java" --class-path "$server_jar" \
  "$source_dir/BytecodeOverlay.java" "$server_jar" "$work/ExtCompat.jar"
"$java_home/bin/javac" --release 21 -proc:none -classpath "$server_jar" -d "$work/bridge" \
  "$source_dir/ExtensionRuntime.java" "$source_dir/DexJarCache.java" \
  "$source_dir/ConstructorRestorer.java" "$source_dir/InvocationLanes.java" "$source_dir/SourceFrames.java" \
  "$source_dir/model/"*.java
"$java_home/bin/javac" --release 21 -proc:none -classpath "$work/bridge:$server_jar" \
  -d "$work/check" "$root_dir/tool/qa/ConversionCheck.java"

# The bridge's memory options: those every device gets, then those of 2 and 3 GB devices or the rest.
options() {
  awk -v device="$1" '
    /compact \? @\[/ { part = "small"; next }
    /^    \] : @\[/ { part = "other"; next }
    /arguments = \[@\[/ { part = "every"; next }
    /^    \]/ { part = "" }
    /size_t heap = / { heap = $4 + 0 }
    part == "small" && device == part && /@"-Xmx%zum"/ { print "-Xmx" heap "m"; next }
    (part == "every" || part == device) && /^ *@"-X(ms|mx|ss|X:)/ { gsub(/^ *@"|",?$/, ""); print }
  ' "$bridge"
}

for device in small other; do
  options="$(options "$device")"
  echo "$device devices:" $options
  # shellcheck disable=SC2086
  class_space="$("$java_home/bin/java" $options -XX:+PrintFlagsFinal -version 2>/dev/null |
    awk '$2 == "CompressedClassSpaceSize" { print $4 }')"
  # iOS leaves an app on a device with up to 3 GB about 1.4 GB in one piece;
  # the JVM's own 1 GB next to the heap ended Kuchie there.
  if [ "${class_space:-1073741824}" -gt 134217728 ]; then
    echo "The JVM would reserve ${class_space:-1 GB} for class data" >&2
    exit 1
  fi
  # shellcheck disable=SC2086
  "$java_home/bin/java" $options --limit-modules java.base \
    -classpath "$work/check:$work/bridge:$work/ExtCompat.jar:$server_jar" ConversionCheck "$@"
done
