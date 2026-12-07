"""Readies the installed Android build template for a Firebase Test Lab APK (ADR 0024).

Only `ORQWA_ANDROID_TEST_LOOP=1 scripts/build-android.sh` runs this; riders' APKs keep Godot's
template as it is. A game-loop test (scripts/perf/testlab.sh) starts the app with TEST_LOOP, and
Godot 4.7's template stands in its way twice:

- It declares `GodotApp` unexported and opens it through the `GodotAppLauncher` activity-alias.
  While that alias exists, Test Lab finds no TEST_LOOP filter at all
  (TEST_LOOP_INTENT_FILTER_NOT_FOUND), wherever the filter sits. So `GodotApp` is exported and
  the alias removed; the launcher's filter moves to `GodotApp` (android/godot's addon).
- Its `singleInstancePerTask` opens `GodotApp` in a task of its own, so the result of Test Lab's
  startActivityForResult comes back at once and the test ends before the measuring has begun.
  A standard activity answers when it finishes.

Godot's export changes other attributes of the activity only, and writes its own manifest to
src/release or src/debug; the alias is removed one level above that, for the variant itself.

Usage: python3 android/test_loop.py <the template's folder, android/build>
"""

import re
import sys
from pathlib import Path

build = Path(sys.argv[1])
manifest = build / "src" / "main" / "AndroidManifest.xml"
text = manifest.read_text(encoding="utf-8")
element = re.compile(r'<activity\b[^>]*?android:name="\.GodotApp"[^>]*>')
found = element.findall(text)
if len(found) != 1:
    sys.exit(f"{manifest}: expected one GodotApp activity, found {len(found)}")
activity = found[0]
UNEXPORTED = 'android:exported="false"'
SINGLE = 'android:launchMode="singleInstancePerTask"'
if UNEXPORTED not in activity or SINGLE not in activity:
    sys.exit(f"{manifest}: GodotApp is not declared unexported and single-instance as expected")
changed = activity.replace(UNEXPORTED, 'android:exported="true"').replace(
    SINGLE, 'android:launchMode="standard"'
)
manifest.write_text(text.replace(activity, changed), encoding="utf-8")

NO_ALIAS = """<?xml version="1.0" encoding="utf-8"?>
<!-- android/test_loop.py: only in Firebase Test Lab APKs. -->
<manifest xmlns:android="http://schemas.android.com/apk/res/android"
    xmlns:tools="http://schemas.android.com/tools">
    <application>
        <activity-alias android:name="com.godot.game.GodotAppLauncher" tools:node="remove" />
    </application>
</manifest>
"""
for variant in ("standardRelease", "standardDebug"):
    folder = build / "src" / variant
    folder.mkdir(parents=True, exist_ok=True)
    (folder / "AndroidManifest.xml").write_text(NO_ALIAS, encoding="utf-8")
