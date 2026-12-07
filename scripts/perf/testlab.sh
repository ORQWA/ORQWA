#!/usr/bin/env sh
# Measures frame rates on Android devices in Firebase Test Lab
# (docs/development.md#measuring-frame-rate). A game-loop test installs the APK on each device and
# starts it with a scenario number (app/tools/measuring.gd): the frame measurer rides the sample
# course and writes frames.csv, which the test pulls back beside its logcat, video and
# screenshots. Runs wherever gcloud is signed in to the project, not in the container:
#   PROJECT=<project> BUCKET=<bucket> scripts/perf/testlab.sh <apk> [scenarios] [devices]
# scenarios, comma-separated: 1 Low part by part, 2 Medium, 3 High, 4 Ultra; 1 unless given. Each
# runs as a test of its own on a fresh install (several in one test were seen to start at once
# with a single-instance activity like Godot's). devices,
# space-separated model,version pairs from `gcloud firebase test android models list`;
# gts7lwifi,33 (Galaxy Tab S7) unless given. GCLOUD names the gcloud to run. The results go to
# OUT_DIR/testlab (screenshots/perf unless set), and every device's samples are added to
# OUT_DIR/frames.csv as <model>-<version>-scenario-<n>, for scripts/perf/compare.py.
set -eu

root="$(cd "$(dirname "$0")/../.." && pwd)"
apk="${1:?the APK to measure, such as a CI run's ORQWA-android-arm64.apk}"
scenarios="${2:-1}"
devices="${3:-gts7lwifi,33}"
project="${PROJECT:?the Google Cloud project with Test Lab}"
bucket="${BUCKET:?the Cloud Storage bucket for the results}"
out="${OUT_DIR:-$root/screenshots/perf}"
gcloud="${GCLOUD:-gcloud}"
# Where measuring.gd has the measurer write on the device: ORQWA's app-specific external storage.
pulled=/sdcard/Android/data/org.orqwa.bike/files/perf
run="perf-$(date -u +%Y%m%d-%H%M%S)"

device_flags=""
for device in $devices; do
    device_flags="$device_flags --device model=${device%,*},version=${device#*,},orientation=landscape"
done

status=0
for scenario in $(echo "$scenarios" | tr ',' ' '); do
    # shellcheck disable=SC2086 # one --device flag per device
    "$gcloud" firebase test android run --project "$project" --type game-loop --app "$apk" \
        --scenario-numbers "$scenario" $device_flags --timeout 30m \
        --directories-to-pull "$pulled" \
        --results-bucket "$bucket" --results-dir "$run/scenario-$scenario" || status=$?
done

mkdir -p "$out/testlab"
if ! "$gcloud" storage cp -r "gs://$bucket/$run" "$out/testlab/" --project "$project"; then
    echo "No results to download from gs://$bucket/$run" >&2
    exit "$((status ? status : 1))"
fi

# Test Lab names each device's folder <model>-<version>-<locale>-<orientation>; a model may
# hold a hyphen itself.
csv="$out/frames.csv"
find "$out/testlab/$run" -name frames.csv | sort | while read -r file; do
    folder="$(echo "${file#"$out/testlab/$run/"}" | cut -d/ -f2)"
    device="$(echo "$folder" | sed 's/-[^-]*-[^-]*$//')"
    if [ ! -f "$csv" ]; then
        head -n 1 "$file" >"$csv"
    fi
    tail -n +2 "$file" | sed "s/^/$device-/" >>"$csv"
done
echo "Test Lab results in $out/testlab/$run; samples added to $csv"
exit "$status"
