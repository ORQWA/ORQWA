# Measures frame rates on this computer's GPU on Windows (docs/development.md#measuring-frame-rate):
# runs the installed ORQWA with the measuring tool (ORQWA_MEASURE=1, app/tools/measuring.gd) and a
# throwaway profile, so the rider's own data, settings and kept worlds stay as they are and the
# app does not look for updates. Runs in PowerShell on the Windows computer itself:
#   $env:COURSE = "C:\...\twann-chasseral.oqc"; $env:PLACES = "2750 9000"
#   $env:TAKE = "floor,kinds,effects"; scripts\perf\windows.ps1 [label]
# APP is the executable to run, C:\Program Files\ORQWA\ORQWA.exe unless set. QUALITY, CAMERA,
# TAKE, FAR, MINIMAP and PIXELS are app/tools/frame_measurer.gd's settings. frames.csv, a
# screenshot of each place and <label>.log go to OUT_DIR, screenshots\perf unless set.
param([string]$Label = "frames")

$ErrorActionPreference = "Stop"
$root = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path
if (-not $env:COURSE) { throw "COURSE: a course file, a GPX route or <world>.oqx#<route id>" }
if (-not $env:PLACES) { throw "PLACES: distances along the route in metres" }
$app = if ($env:APP) { $env:APP } else { "C:\Program Files\ORQWA\ORQWA.exe" }
$out = if ($env:OUT_DIR) { $env:OUT_DIR } else { Join-Path $root "screenshots\perf" }
New-Item -ItemType Directory -Force -Path $out | Out-Null
$out = (Resolve-Path $out).Path
# The course path is read by the app, from its own working directory.
$courseFile = ($env:COURSE -split "#")[0]
$course = (Resolve-Path $courseFile).Path + $env:COURSE.Substring($courseFile.Length)

# ORQWA keeps its data under APPDATA and this computer's settings and kept worlds under
# LOCALAPPDATA (core/orqwa-app/src/paths.rs): a scratch pair keeps the rider's own untouched.
$scratch = Join-Path $env:TEMP "orqwa-measure"
if (Test-Path $scratch) { Remove-Item -Recurse -Force $scratch }
$data = Join-Path $scratch "data"
$cache = Join-Path $scratch "cache"
New-Item -ItemType Directory -Force -Path $data, (Join-Path $cache "orqwa") | Out-Null
Set-Content -Path (Join-Path $cache "orqwa\computer.toml") -Value "check_updates = false"

$saved = @{}
$names = "APPDATA", "LOCALAPPDATA", "ORQWA_MEASURE", "TIMED", "LABEL", "OUT_DIR", "COURSE"
foreach ($name in $names) {
    $saved[$name] = [Environment]::GetEnvironmentVariable($name)
}
$env:APPDATA = $data
$env:LOCALAPPDATA = $cache
$env:ORQWA_MEASURE = "1"
$env:TIMED = "1"
$env:LABEL = $Label
$env:OUT_DIR = $out
$env:COURSE = $course
if (-not $env:QUALITY) { $env:QUALITY = "ultra" }
if (-not $env:CAMERA) { $env:CAMERA = "0" }
if (-not $env:FAR) { $env:FAR = "600" }
if (-not $env:MINIMAP) { $env:MINIMAP = "close" }

$log = Join-Path $out "$Label.log"
try {
    # Piped, PowerShell waits for the app and keeps its output.
    & $app --resolution 1600x900 --windowed 2>&1 | Tee-Object -FilePath $log |
        Select-String -Pattern "^PERF|SCRIPT ERROR"
    $status = $LASTEXITCODE
} finally {
    foreach ($name in $saved.Keys) {
        [Environment]::SetEnvironmentVariable($name, $saved[$name])
    }
    if (Test-Path $scratch) { Remove-Item -Recurse -Force $scratch }
}
exit $status
