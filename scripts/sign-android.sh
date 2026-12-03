#!/usr/bin/env sh
# Signs the APK scripts/build-android.sh exports unsigned (ADR 0024): aligned, signed with ORQWA's
# release key when ORQWA_RELEASE_KEYSTORE is set and with the debug key otherwise, then verified.
# Signing is apart from the build so the release key never meets the third-party code a build
# runs (crate build scripts, Gradle and its plugins): CI signs in a job that builds nothing.
# Needs only the Android SDK's build tools and Java's keytool: the Android container has them, as
# do GitHub's Ubuntu runners.
# Usage: scripts/sign-android.sh <unsigned.apk> <signed.apk>
set -eu

unsigned="${1:?usage: $0 <unsigned.apk> <signed.apk>}"
signed="${2:?usage: $0 <unsigned.apk> <signed.apk>}"
: "${ANDROID_HOME:?Set ANDROID_HOME to the Android SDK}"
# The build tools android/Dockerfile installs (ANDROID_BUILD_TOOLS); keep the two equal.
tools="$ANDROID_HOME/build-tools/36.1.0"
test -x "$tools/apksigner" || { echo "No Android build tools 36.1.0 in $ANDROID_HOME" >&2; exit 1; }

if [ -n "${ORQWA_RELEASE_KEYSTORE:-}" ]; then
    : "${ORQWA_RELEASE_KEYSTORE_PASSWORD:?Set it with ORQWA_RELEASE_KEYSTORE}"
    keystore="$ORQWA_RELEASE_KEYSTORE"
    password=ORQWA_RELEASE_KEYSTORE_PASSWORD
    # Discover the existing signing identity without tying builds to a historical alias.
    alias="$(keytool -J-Duser.language=en -J-Duser.country=US -list -v \
        -keystore "$keystore" -storepass:env ORQWA_RELEASE_KEYSTORE_PASSWORD |
        awk '/^Alias name: / { alias = substr($0, 13) }
             /^Entry type: PrivateKeyEntry/ { print alias; count++ }
             END { if (count != 1) exit 1 }')" || {
        echo 'The release keystore must contain exactly one signing key.' >&2
        exit 1
    }
else
    # One per developer, as Android Studio keeps one: in the Gradle volume, not the image, so a
    # rebuilt image still signs alike and an update installs over the APK already on a device.
    keystore="${ORQWA_DEBUG_KEYSTORE:-/root/.gradle/orqwa-debug.keystore}"
    test -s "$keystore" || keytool -genkeypair -keystore "$keystore" -storepass android \
        -alias androiddebugkey -keypass android -keyalg RSA -validity 10000 \
        -dname "CN=Android Debug,O=Android,C=US" >/dev/null 2>&1
    ORQWA_DEBUG_KEYSTORE_PASSWORD=android
    export ORQWA_DEBUG_KEYSTORE_PASSWORD
    password=ORQWA_DEBUG_KEYSTORE_PASSWORD
    alias=androiddebugkey
fi

aligned="$(mktemp)"
trap 'rm -f "$aligned"' EXIT INT TERM
# Native libraries on 16 KB pages, as Android 15 devices need; everything else on 4 bytes.
"$tools/zipalign" -f -P 16 4 "$unsigned" "$aligned"
# Scheme v2 only, as Godot's Gradle build signed every release so far (v1 is for Android 6 and
# older); v4 would be a separate .idsig file, only for streaming installs over adb.
"$tools/apksigner" sign --ks "$keystore" --ks-key-alias "$alias" \
    --ks-pass "env:$password" --key-pass "env:$password" \
    --v1-signing-enabled false --v2-signing-enabled true --v3-signing-enabled false \
    --v4-signing-enabled false --out "$signed" "$aligned"
"$tools/apksigner" verify "$signed"
echo "Signed $signed"
