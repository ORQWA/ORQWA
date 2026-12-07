"""Exports Godot's own activity in the installed Android build template (ADR 0024).

Godot declares `GodotApp` with `android:exported="false"` and opens it through the exported
`GodotAppLauncher` alias. Firebase Test Lab starts a game-loop test (scripts/perf/testlab.sh) only
at an exported activity, never at an alias, so ORQWA's TEST_LOOP filter needs `GodotApp` itself
exported. That opens nothing new: the alias already lets any app start `GodotApp` with any intent.
Godot's export changes other attributes of the activity only, so the template's value stays.

Usage: python3 android/export_activity.py <the template's folder, android/build>
"""

import re
import sys
from pathlib import Path

manifest = Path(sys.argv[1]) / "src" / "main" / "AndroidManifest.xml"
text = manifest.read_text(encoding="utf-8")
godot_app = re.compile(
    r'(<activity\b[^>]*?android:name="\.GodotApp"[^>]*?android:exported=")false(")', re.S
)
changed, count = godot_app.subn(r"\1true\2", text)
if count != 1:
    sys.exit(f"{manifest}: GodotApp is no longer declared unexported as expected")
manifest.write_text(changed, encoding="utf-8")
