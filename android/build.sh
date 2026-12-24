#!/usr/bin/env bash
set -eu
cd "$(dirname "$0")"
: "${ANDROID_HOME:?Set ANDROID_HOME to your Android SDK}"
tools="${BUILD_TOOLS:-$ANDROID_HOME/build-tools/35.0.0}"
platform="${ANDROID_JAR:-$ANDROID_HOME/platforms/android-35/android.jar}"
export PATH="$tools:$PATH"
umask 077
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
mkdir -p build "$stage"/{classes,assets,res/drawable-nodpi}
cp ../LICENSE "$stage/assets/LICENSE"
cp ../ios/SevenDuo/Assets.xcassets/AppIcon.appiconset/Icon.png "$stage/res/drawable-nodpi/icon.png"
manifest=AndroidManifest.xml
sources=(Terminal.java Chat.java)
output=build/7CLI-Android.apk
if [[ "${1:-}" == --test ]]; then
    manifest="$stage/AndroidManifest.xml"
    sed -e '/android.permission.INTERNET/d' -e 's/package="quest.dexedrne.sevenduo"/package="quest.dexedrne.sevenduo.test"/' \
        -e 's/android:name=".Terminal"/android:name="quest.dexedrne.sevenduo.Offline"/' AndroidManifest.xml > "$manifest"
    sources+=(tests/Offline.java)
    output=build/7CLI-Test.apk
fi
aapt2 compile --dir "$stage/res" -o "$stage/res.zip"
aapt2 link -I "$platform" -A "$stage/assets" --manifest "$manifest" -o "$stage/app.apk" "$stage/res.zip"
javac -encoding UTF-8 --release 17 -classpath "$platform" -d "$stage/classes" "${sources[@]}"
jar cf "$stage/app.jar" -C "$stage/classes" .
d8 --lib "$platform" --min-api 28 --output "$stage" "$stage/app.jar"
zip -jq "$stage/app.apk" "$stage/classes.dex"
zipalign -f 4 "$stage/app.apk" "$stage/aligned.apk"
# A local development key, never checked in.
keystore="${XDG_DATA_HOME:-$HOME/.local/share}/7cli/android-dev.jks"
mkdir -p "$(dirname "$keystore")"
if [ ! -f "$keystore" ]; then
    keytool -genkeypair -keystore "$keystore" -storepass android -keypass android -alias debugkey \
        -keyalg RSA -keysize 3072 -validity 3650 -dname 'CN=7CLI Mobile Development'
fi
apksigner sign --ks "$keystore" --ks-pass pass:android --out "$output" "$stage/aligned.apk"
apksigner verify "$output"
echo "Built android/$output"
