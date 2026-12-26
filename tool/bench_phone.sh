#!/usr/bin/env bash
# The frame benchmark on an Android phone (`mise run bench:phone`,
# benchmarks/README.md). Builds benchmarks/widget/lib/phone_main.dart in
# profile mode, installs it with adb, runs it and prints its report.
set -euo pipefail

passes=$1 updates=$2
root=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=tool/mobile_app.sh
source "$root/tool/mobile_app.sh"
adb=${ANDROID_HOME:?set it to an Android SDK with platform-tools}/platform-tools/adb
app=$root/benchmarks/widget/build/phone
org=io.github.alonsomcarlos
name=ghostty_dart_phone_bench
fonts=/data/local/tmp/$name
tag=GhosttyBench

"$adb" get-state >/dev/null
prop() { "$adb" shell getprop "$1" | tr -d '\r'; }
heat() { "$adb" shell dumpsys thermalservice | tr -d '\r' | sed -n 's/^Thermal Status: //p'; }

mobile_app "$root" "$app" "$name" android "  ghostty_dart_widget_benchmarks:
    path: $root/benchmarks/widget"
echo "export 'package:ghostty_dart_widget_benchmarks/phone_main.dart';" >"$app/lib/main.dart"
(cd "$app" && flutter build apk --profile --target-platform android-arm64 \
  --dart-define=BENCH_PASSES="$passes" --dart-define=BENCH_UPDATES="$updates" \
  --dart-define=BENCH_FONT_DIR="$fonts")

cleanup() { "$adb" shell rm -rf "$fonts"; }
trap cleanup EXIT
"$adb" shell mkdir -p "$fonts"
"$adb" push "$root"/packages/ghostty_dart_flutter/test/fonts/JetBrainsMono-*.ttf "$fonts/" >/dev/null
echo "Installing: the phone may ask to confirm." >&2
"$adb" install -r "$app/build/app/outputs/flutter-apk/app-profile.apk" >&2
before=$(heat)
"$adb" shell am force-stop "$org.$name"
"$adb" shell am start -W -n "$org.$name/.MainActivity" >/dev/null
echo "Measuring: keep the phone plugged in, awake and untouched." >&2
"$adb" logcat -v raw -T 1 -m 1 -e '^DONE' -s "$tag:E" >/dev/null

echo "Android $(prop ro.build.version.release), SoC $(prop ro.soc.model), $(date -u +%F); thermal status $before before, $(heat) after"
echo
"$adb" logcat -d -v raw -s "$tag:E" | tr -d '\r' |
  awk '/^BEGIN/ { out = ""; next } /^RAN |^DONE|^-----/ { next } { out = out $0 "\n" } END { printf "%s", out }' |
  tee "$root/benchmarks/widget/build/phone_bench.md"
