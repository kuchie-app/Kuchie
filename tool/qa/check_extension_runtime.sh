#!/bin/sh
# Builds the iPhone extension runtime's own classes as prepare.sh does and
# checks that extensions' JavaScript runs on them, and that the listener rests
# once iOS has taken its socket. Needs JDK 21.
#
# KUCHIE_EXTENSION_ARCHIVES names the folder that keeps the server JAR.
set -eu

root_dir="$(CDPATH='' cd -- "$(dirname -- "$0")/../.." && pwd)"
source_dir="$root_dir/ios/MihonRuntime"
archives="${KUCHIE_EXTENSION_ARCHIVES:-$source_dir/.archives}"
java_home="${JAVA_HOME:-}"
[ -n "$java_home" ] || java_home="$(/usr/libexec/java_home -v 21)"

mkdir -p "$archives"
work="$(mktemp -d "${TMPDIR:-/tmp}/kuchie-runtime-check.XXXXXX")"
trap 'rm -rf "$work"' EXIT
server_jar="$archives/MExtensionServer-ios.jar"
"$source_dir/fetch_server.sh" "$server_jar"

"$java_home/bin/java" --class-path "$server_jar" \
  "$source_dir/BytecodeOverlay.java" "$server_jar" "$work/ExtCompat.jar"
"$java_home/bin/javac" --release 21 -proc:none -classpath "$server_jar" -d "$work/bridge" \
  "$source_dir/ExtensionRuntime.java" "$source_dir/DexJarCache.java" \
  "$source_dir/ConstructorRestorer.java" "$source_dir/InvocationLanes.java" \
  "$source_dir/SourceApi.java" "$source_dir/QuickJs.java"
"$java_home/bin/javac" --release 21 -proc:none -classpath "$work/bridge:$server_jar" \
  -d "$work/check" "$root_dir/tool/qa/QuickJsCheck.java"

# As on iPhone: the base module only, and no just-in-time compiler.
"$java_home/bin/java" -Xint -Xmx256m --limit-modules java.base \
  -classpath "$work/check:$work/bridge:$work/ExtCompat.jar:$server_jar" QuickJsCheck

# In a preview of JDK 21: calling the system function that takes the sockets.
"$java_home/bin/javac" --release 21 --enable-preview -proc:none \
  -classpath "$work/bridge:$server_jar" -d "$work/check" "$root_dir/tool/qa/ListenerCheck.java"
"$java_home/bin/java" -Xint -Xmx256m --limit-modules java.base,java.logging --enable-preview \
  --enable-native-access=ALL-UNNAMED "-Djava.io.tmpdir=$work" "-Duser.home=$work" \
  -classpath "$work/check:$work/bridge:$work/ExtCompat.jar:$server_jar" ListenerCheck
