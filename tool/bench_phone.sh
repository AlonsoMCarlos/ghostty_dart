#!/usr/bin/env bash
# The frame benchmark on an Android phone (`mise run bench:phone`,
# benchmarks/README.md). Builds benchmarks/widget/lib/phone_main.dart in
# profile mode, installs it with adb, runs it and prints its report.
#
# The Android project is generated in the ignored build folder, not
# committed: outside the workspace the build hook takes the published arm64
# library, as in any app, and not the host's (root pubspec.yaml). It
# resolves with the workspace's pubspec.lock.
set -euo pipefail

passes=$1 updates=$2
root=$(cd "$(dirname "$0")/.." && pwd)
adb=${ANDROID_HOME:?set it to an Android SDK with platform-tools}/platform-tools/adb
app=$root/benchmarks/widget/build/phone
org=io.github.alonsomcarlos
name=ghostty_dart_phone_bench
fonts=/data/local/tmp/$name
tag=GhosttyBench

"$adb" get-state >/dev/null
prop() { "$adb" shell getprop "$1" | tr -d '\r'; }
heat() { "$adb" shell dumpsys thermalservice | tr -d '\r' | sed -n 's/^Thermal Status: //p'; }

flutter create --no-pub --platforms=android --org "$org" --project-name "$name" "$app" >/dev/null
rm -rf "$app/test" "$app/analysis_options.yaml"
cat >"$app/pubspec.yaml" <<PUBSPEC
name: $name
publish_to: none
environment:
  sdk: ^3.11.0
dependencies:
  flutter:
    sdk: flutter
  ghostty_dart_widget_benchmarks:
    path: $root/benchmarks/widget
dependency_overrides:
  ghostty_dart:
    path: $root/packages/ghostty_dart
  ghostty_dart_flutter:
    path: $root/packages/ghostty_dart_flutter
PUBSPEC
echo "export 'package:ghostty_dart_widget_benchmarks/phone_main.dart';" >"$app/lib/main.dart"
cp "$root/pubspec.lock" "$app/pubspec.lock"
(cd "$app" && flutter pub get >/dev/null)
hosted() { awk '/^  [a-z_0-9]+:$/ { name = $1 } /^      sha256:/ { print name, $2 }' "$1" | sort; }
if [ -n "$(comm -13 <(hosted "$root/pubspec.lock") <(hosted "$app/pubspec.lock"))" ]; then
  echo "bench:phone: the app resolved packages that pubspec.lock does not have" >&2
  exit 1
fi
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
