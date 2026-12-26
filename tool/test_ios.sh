#!/usr/bin/env bash
# Touch, the soft keyboard and rotation on the iOS simulator
# (`mise run test:ios`). Builds an app around
# benchmarks/widget/test_driver/touch_app.dart and runs TouchTest.swift on a
# simulator of its own, with the newest iOS that Xcode has.
#
# Needs macOS with Xcode.
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=tool/native/lib.sh
source "$root/tool/native/lib.sh"
# shellcheck source=tool/mobile_app.sh
source "$root/tool/mobile_app.sh"

[[ "$(uname -s)" == Darwin ]] || die "the iOS simulator needs macOS"

out=$root/benchmarks/widget/build/ios
app=$out/app
name=ghostty_dart_ios_test

rm -rf "$out"
mkdir -p "$out"

simulator=$(xcrun simctl create "$name" com.apple.CoreSimulator.SimDeviceType.iPhone-17)
trap 'xcrun simctl delete "$simulator"' EXIT

# prepare: boots the simulator with an English and a Japanese keyboard, which it
# reads when it boots. The first boot drops what is written before it. The first
# keyboard would show an introduction over its keys.
prepare() {
  xcrun simctl bootstatus "$simulator" -b
  local write=(xcrun simctl spawn "$simulator" defaults write)
  "${write[@]}" -g AppleLanguages -array en-US ja-US
  "${write[@]}" -g AppleKeyboards -array "en_US@sw=QWERTY;hw=Automatic" \
    "ja_JP-Kana@sw=Kana;hw=Automatic" "emoji@sw=Emoji"
  "${write[@]}" -g AppleKeyboardsExpanded -int 1
  "${write[@]}" com.apple.keyboard.preferences DidShowContinuousPathIntroduction -bool true
  xcrun simctl shutdown "$simulator"
  xcrun simctl bootstatus "$simulator" -b
}
prepare >"$out/boot.txt" 2>&1 &
boot=$!

mobile_app "$root" "$app" "$name" ios "  flutter_driver:
    sdk: flutter
  ghostty_dart:
  ghostty_dart_flutter:"
cp "$root/benchmarks/widget/test_driver/touch_app.dart" "$app/lib/main.dart"
cp "$root/benchmarks/widget/test_driver/TouchTest.swift" "$app/ios/RunnerTests/RunnerTests.swift"
# Flutter's template has unit tests, which run inside the app and cannot touch
# it from outside.
perl -pi -e 's/bundle\.unit-test/bundle.ui-testing/;
  s/TEST_HOST = .*/TEST_TARGET_NAME = Runner;/;
  $_ = "" if /BUNDLE_LOADER/' "$app/ios/Runner.xcodeproj/project.pbxproj"
(cd "$app" && flutter build ios --simulator --debug --config-only)

# xcode <action> [option]...: its log is long, so only the end of a failure.
xcode() {
  xcodebuild "$1" -workspace "$app/ios/Runner.xcworkspace" -scheme Runner \
    -destination "id=$simulator" -derivedDataPath "$out/derived" "${@:2}" \
    >"$out/$1.txt" 2>&1 || {
    tail -n 200 "$out/$1.txt"
    return 1
  }
}

xcode build-for-testing
wait "$boot" || {
  tail -n 40 "$out/boot.txt"
  die "the simulator did not boot"
}

status=0
xcode test-without-building -parallel-testing-enabled NO \
  -resultBundlePath "$out/result.xcresult" || status=$?
grep -E "^Test Case .*(passed|failed)|error:|iOS Simulator" "$out/test-without-building.txt" || true
xcrun xcresulttool export attachments --path "$out/result.xcresult" \
  --output-path "$out/shots" >/dev/null || true
exit "$status"
