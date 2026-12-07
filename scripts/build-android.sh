#!/usr/bin/env sh
# Builds the Android APK (ADR 0024) in the Android container: ORQWA's core for 64-bit ARM, the
# project copied to a build folder with what only Android needs (its export preset, ORQWA's
# Android plugin and Godot's Android build), exported unsigned to
# dist/ORQWA-android-arm64-unsigned.apk and signed with the debug key to
# dist/ORQWA-android-arm64.apk. ORQWA_ANDROID_UNSIGNED=1 stops before signing, as CI does: it
# signs in a job of its own (scripts/sign-android.sh), so the release key is never present while
# a build runs third-party code. ORQWA_ANDROID_EXPORT=release exports Godot's release build
# rather than its debug build, for releases. ORQWA_ANDROID_TEST_LOOP=1 builds instead the APK
# Firebase Test Lab measures frames with (scripts/perf/testlab.sh, android/test_loop.py), as
# dist/ORQWA-android-arm64-testloop.apk: never one for riders.
# The project itself stays as it is: Android's texture formats alone would re-import every
# texture into the committed .import files.
# Usage: scripts/android.sh scripts/build-android.sh [debug|release]
set -eu

if [ -n "${ORQWA_RELEASE_KEYSTORE:-}${ORQWA_RELEASE_KEYSTORE_PASSWORD:-}" ]; then
    echo 'The release key must not be present during a build: sign afterwards with' >&2
    echo 'scripts/sign-android.sh.' >&2
    exit 1
fi

profile="${1:-debug}"
root="$(cd "$(dirname "$0")/.." && pwd)"
stage=/tmp/orqwa-android
triple=aarch64-linux-android
bin="$ANDROID_NDK_ROOT/toolchains/llvm/prebuilt/linux-x86_64/bin"

case "$profile" in
    debug) cargo_flags="" ;;
    release) cargo_flags="--release" ;;
    *) echo "usage: $0 [debug|release]" >&2; exit 1 ;;
esac
case "${ORQWA_ANDROID_EXPORT:-debug}" in
    debug | release) export_kind="${ORQWA_ANDROID_EXPORT:-debug}" ;;
    *) echo "ORQWA_ANDROID_EXPORT must be debug or release" >&2; exit 1 ;;
esac

# ORQWA's core, with FFmpeg as the image builds it for Android and bindgen reading Android's
# headers. Match ORQWA's Android 10 minimum: API 24 has no AAudio for group voice.
# shellcheck disable=SC2086 # cargo_flags is intentionally empty or a single flag
FFMPEG_DIR=/opt/ffmpeg-android \
    CARGO_TARGET_AARCH64_LINUX_ANDROID_LINKER="$bin/aarch64-linux-android29-clang" \
    CC_aarch64_linux_android="$bin/aarch64-linux-android29-clang" \
    AR_aarch64_linux_android="$bin/llvm-ar" \
    BINDGEN_EXTRA_CLANG_ARGS="--target=aarch64-linux-android29 --sysroot=$bin/../sysroot" \
    cargo build --manifest-path "$root/core/Cargo.toml" -p orqwa-gd --locked \
    --target "$triple" $cargo_flags

rm -rf "$stage"
mkdir -p "$stage/app"
# The project without its import cache and the desktop libraries; the editor exporting it needs
# this system's extension to load ORQWA's classes.
tar -C "$root/app" --exclude=./.godot --exclude=./bin --exclude=./android -cf - . |
    tar -C "$stage/app" -xf -
"$root/scripts/build-gdext.sh" release >/dev/null
mkdir -p "$stage/app/bin/android"
cp "$root/app/bin/liborqwa_gd.so" "$stage/app/bin/"
"$bin/llvm-strip" -o "$stage/app/bin/android/liborqwa_gd.so" \
    "$root/core/target/$triple/$profile/liborqwa_gd.so"
cp -r "$root/android/godot/addons" "$stage/app/"
python3 "$root/android/stage.py" "$stage/app" "$root/android/godot/export_preset.cfg" \
    "$root/core/Cargo.lock" "$root/core/Cargo.toml"

# Godot's Android build, then ORQWA's plugin built with its Gradle, btleplug's Java sources
# taken from the crate cargo built.
# What the editor's "Install Android Build Template" does, without the editor that stays open.
mkdir -p "$stage/app/android/build"
templates="/root/.local/share/godot/export_templates/$(godot --version | cut -d. -f1-3).stable"
unzip -q "$templates/android_source.zip" -d "$stage/app/android/build"
cp "$templates/version.txt" "$stage/app/android/.build_version"
touch "$stage/app/android/build/.gdignore"
apk_name=ORQWA-android-arm64
if [ "${ORQWA_ANDROID_TEST_LOOP:-}" = 1 ]; then
    python3 "$root/android/test_loop.py" "$stage/app/android/build"
    apk_name=ORQWA-android-arm64-testloop
fi
btleplug="$(cargo metadata --format-version 1 --manifest-path "$root/core/Cargo.toml" |
    python3 -c 'import json, os, sys
for p in json.load(sys.stdin)["packages"]:
    if p["name"] == "btleplug":
        print(os.path.join(os.path.dirname(p["manifest_path"]), "src/droidplug/java/src/main/java"))')"
cp -r "$root/android/plugin" "$stage/plugin"
(cd "$stage/app/android/build" && sh ./gradlew --quiet -p "$stage/plugin" assembleRelease \
    -Pbtleplug="$btleplug")
mkdir -p "$stage/app/addons/orqwa_android/bin"
cp "$stage/plugin/build/outputs/aar/orqwa-android-release.aar" \
    "$stage/app/addons/orqwa_android/bin/"

godot --headless --path "$stage/app" --import >/dev/null 2>&1 || true
mkdir -p "$root/dist"
unsigned="$root/dist/$apk_name-unsigned.apk"
apk="$root/dist/$apk_name.apk"
rm -f "$unsigned" "$apk"
# The export preset leaves the APK unsigned (package/signed=false).
godot --headless --path "$stage/app" "--export-$export_kind" "Android" "$unsigned"
test -s "$unsigned" || { echo "no APK exported" >&2; exit 1; }
echo "Built $unsigned"
if [ -z "${ORQWA_ANDROID_UNSIGNED:-}" ]; then
    "$root/scripts/sign-android.sh" "$unsigned" "$apk"
fi
