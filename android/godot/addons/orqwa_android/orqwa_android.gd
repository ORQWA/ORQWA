@tool
extends EditorPlugin
## Puts ORQWA's Android plugin (android/plugin, built by scripts/build-android.sh) into Android
## exports (ADR 0024). Copied into the Android build's copy of the project only.

var _export: OrqwaAndroidExport


func _enter_tree() -> void:
	_export = OrqwaAndroidExport.new()
	add_export_plugin(_export)


func _exit_tree() -> void:
	remove_export_plugin(_export)
	_export = null


class OrqwaAndroidExport:
	extends EditorExportPlugin

	const VERIFIER_VERSION: String = "res://addons/orqwa_android/verifier_version.txt"
	const VERIFIER_REPOSITORY: String = (
		"https://github.com/rustls/rustls-platform-verifier/raw/maven-archive/"
		+ "android-release-support/maven/"
	)

	func _get_name() -> String:
		return "OrqwaAndroid"

	func _supports_platform(platform: EditorExportPlatform) -> bool:
		return platform is EditorExportPlatformAndroid

	func _get_android_libraries(_platform: EditorExportPlatform, _debug: bool) -> PackedStringArray:
		return PackedStringArray(["orqwa_android/bin/orqwa-android-release.aar"])

	# Only in the APK for Firebase Test Lab (ORQWA_ANDROID_TEST_LOOP=1, scripts/perf/testlab.sh):
	# Test Lab's game-loop tests start ORQWA with TEST_LOOP, which the plugin acts on only on
	# Test Lab's devices (testLoopScenario). There android/test_loop.py removes Godot's launcher
	# alias, so its filter comes here too. Godot drops a LAUNCHER category written with double
	# quotes from these contents, meant for the alias alone: hence the single quotes.
	func _get_android_manifest_activity_element_contents(
		_platform: EditorExportPlatform, _debug: bool
	) -> String:
		if not _test_loop():
			return ""
		return """
			<intent-filter>
				<action android:name="android.intent.action.MAIN" />
				<category android:name="android.intent.category.DEFAULT" />
				<category android:name='android.intent.category.LAUNCHER' />
			</intent-filter>
			<intent-filter>
				<action android:name="com.google.intent.action.TEST_LOOP" />
				<category android:name="android.intent.category.DEFAULT" />
				<data android:mimeType="application/javascript" />
			</intent-filter>
"""

	# How many game-loop scenarios the Test Lab APK has: those of the frame measurer.
	func _get_android_manifest_application_element_contents(
		_platform: EditorExportPlatform, _debug: bool
	) -> String:
		if not _test_loop():
			return ""
		var measuring: GDScript = load("res://tools/measuring.gd")
		var scenarios: Dictionary = measuring.get_script_constant_map()["SCENARIOS"]
		return (
			'<meta-data android:name="com.google.test.loops" android:value="%d" />\n'
			% scenarios.size()
		)

	func _test_loop() -> bool:
		return OS.get_environment("ORQWA_ANDROID_TEST_LOOP") == "1"

	# HTTPS's certificate checks through Android: rustls-platform-verifier's Java part, in the
	# version Cargo.lock names (written beside this script by the build), from its own archive.
	func _get_android_dependencies(
		_platform: EditorExportPlatform, _debug: bool
	) -> PackedStringArray:
		var version: String = FileAccess.get_file_as_string(VERIFIER_VERSION).strip_edges()
		return PackedStringArray(["org.rustls:rustls-platform-verifier:%s" % version])

	func _get_android_dependencies_maven_repos(
		_platform: EditorExportPlatform, _debug: bool
	) -> PackedStringArray:
		return PackedStringArray([VERIFIER_REPOSITORY])
