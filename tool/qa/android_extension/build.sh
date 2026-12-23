#!/bin/sh
# Builds a small Mihon extension for testing Kuchie's Android runtime, and the store that serves it.
#   tool/qa/android_extension/build.sh <output directory>
# It needs the extensions module compiled first (android/gradlew :extensions:assembleDebug), and
# reads the feeds of tool/qa/local_source.py:
#   python3 tool/qa/local_source.py &
#   python3 -m http.server 14570 --bind 127.0.0.1 --directory <output directory>/store &
#   adb reverse tcp:14568 tcp:14568 && adb reverse tcp:14570 tcp:14570
# Then add http://127.0.0.1:14570/index.min.json as a store, in a debug build or a release build
# made with --dart-define=KUCHIE_QA_STORE=true.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../../.." && pwd)
out=${1:?output directory}
sdk=${ANDROID_HOME:-$HOME/Library/Android/sdk}
tools=$sdk/build-tools/36.0.0
platform=$sdk/platforms/android-36/android.jar
cache=${GRADLE_USER_HOME:-$HOME/.gradle}/caches/modules-2/files-2.1
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$out/store/apk" "$work/classes" "$work/aar"

newest() { find "$cache/$1" -name "$2" ! -name '*sources*' | sort | tail -1; }
aar() { unzip -qo "$(newest "$1" "$2")" classes.jar -d "$work/aar/$3" && echo "$work/aar/$3/classes.jar"; }
classpath=$root/build/extensions/intermediates/compile_library_classes_jar/debug/bundleLibCompileToJarDebug/classes.jar
for jar in \
  "$(aar com.squareup.okhttp3/okhttp-android/5.4.0 '*.aar' okhttp)" \
  "$(aar androidx.preference/preference/1.2.1 '*.aar' preference)" \
  "$(aar app.cash.quickjs/quickjs-android '*.aar' quickjs)" \
  "$(newest org.jsoup/jsoup '*.jar')" "$(newest io.reactivex/rxjava '*.jar')" \
  "$(newest com.squareup.okio/okio-jvm '*.jar')" "$(newest org.jetbrains.kotlin/kotlin-stdlib '*.jar')" \
  "$(newest org.jetbrains.kotlinx/kotlinx-serialization-json-jvm '*.jar')" \
  "$(newest org.jetbrains.kotlinx/kotlinx-coroutines-core-jvm '*.jar')"; do
  classpath=$classpath:$jar
done

javac -nowarn --release 11 -cp "$platform:$classpath" -d "$work/classes" "$here"/*.java
set --
IFS=:
for jar in $classpath; do set -- "$@" --classpath "$jar"; done
unset IFS
"$tools/d8" --release --min-api 24 --lib "$platform" "$@" --output "$work" "$work"/classes/eu/kanade/tachiyomi/extension/en/qalantern/*.class
"$tools/aapt2" link -I "$platform" --manifest "$here/AndroidManifest.xml" \
  --min-sdk-version 24 --target-sdk-version 34 -o "$work/unsigned.apk"
(cd "$work" && zip -q unsigned.apk classes.dex)
"$tools/zipalign" -f 4 "$work/unsigned.apk" "$work/aligned.apk"

key=$out/qa.keystore
[ -f "$key" ] || keytool -genkeypair -keystore "$key" -storepass android -keypass android -alias qa \
  -keyalg RSA -validity 9000 -dname 'CN=Kuchie QA' 2>/dev/null
"$tools/apksigner" sign --ks "$key" --ks-pass pass:android --out "$out/store/apk/qa-lantern.apk" "$work/aligned.apk"
rm -f "$out/store/apk/qa-lantern.apk.idsig"
signer=$("$tools/apksigner" verify --print-certs "$out/store/apk/qa-lantern.apk" | sed -n 's/.*SHA-256 digest: //p' | head -1)
cat > "$out/store/index.min.json" <<JSON
[{"name":"Tachiyomi: QA Lantern","pkg":"eu.kanade.tachiyomi.extension.en.qalantern","apk":"qa-lantern.apk","lang":"all","code":1,"version":"1.4.1","nsfw":0,"sources":[{"name":"QA Lantern","lang":"en","id":"1"}]}]
JSON
cat > "$out/store/repo.json" <<JSON
{"meta":{"name":"Kuchie QA","website":"http://127.0.0.1:14570","signingKeyFingerprint":"$signer"}}
JSON
echo "$out/store/apk/qa-lantern.apk"
