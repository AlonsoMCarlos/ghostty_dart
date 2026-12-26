#!/usr/bin/env bash
# Touch, the soft keyboard and rotation on the Android emulator
# (`mise run test:android`). Builds an app around
# benchmarks/widget/test_driver/touch_app.dart, boots an emulator for each
# API level given and runs touch_test.dart against it.
#
# Usage: tool/test_android.sh [36|24]...     (both by default)
#
# Needs Linux on x86-64 with /dev/kvm, an Android SDK with platform-tools
# (ANDROID_HOME) and a JDK. The emulator and the system images are Google's,
# pinned here and kept in .native-cache/android/ (about 10 GB).
set -euo pipefail
[[ $# -gt 0 ]] || set -- 36 24

root=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=tool/native/lib.sh
source "$root/tool/native/lib.sh"
# shellcheck source=tool/mobile_app.sh
source "$root/tool/mobile_app.sh"

[[ "$(uname -sm)" == "Linux x86_64" ]] || die "the emulator is pinned for Linux on x86-64"
[[ -r /dev/kvm && -w /dev/kvm ]] || die "no access to /dev/kvm (add your user to its group: sudo usermod -aG kvm \$USER)"
export ADB=${ANDROID_HOME:?set it to an Android SDK with platform-tools}/platform-tools/adb

repository=https://dl.google.com/android/repository
cache=$root/.native-cache/android
sdk=$cache/sdk
out=$root/benchmarks/widget/build/android
app=$out/app
name=ghostty_dart_android_test
port=5584
export ANDROID_SERIAL=emulator-$port
package=io.github.alonsomcarlos.$name
export COMPONENT=$package/.MainActivity

# unpack <url> <sha256> <dest>: <dest> with the verified archive's content.
unpack() {
  local url=$1 sha256=$2 dest=$3 zip="$cache/${1##*/}"
  [[ -d "$dest" ]] && return
  mkdir -p "$cache"
  fetch_verified "$url" "$zip" "$sha256"
  rm -rf "$dest.part"
  mkdir -p "$dest.part"
  unzip -q "$zip" -d "$dest.part"
  # Every archive has one folder at its root.
  mv "$dest.part"/* "$dest"
  rmdir "$dest.part"
  # A runner has little disk, and never needs the archive again.
  if [[ -n "${CI:-}" ]]; then rm "$zip"; fi
}

# The image of an API level. sha256 of files that had the sha1 of Google's
# index (sys-img2-3.xml) on 2026-12-25.
image() {
  case "$1" in
    # Memory pages of 16 KB, which Google Play requires of app updates from
    # 2027-02-01, and Gboard. Revision 7, 2025-08-20.
    36)
      tag=google_apis_ps16k page=16384 ram=4096 patience=300
      unpack "$repository/sys-img/google_apis/x86_64-ps16k-36_r07.zip" \
        56005e428f0d30105789bde96f60bbd32c5c62e710321abd7c10f9e591889ff7 \
        "$sdk/system-images/android-36/$tag/x86_64"
      ;;
    # The oldest Android the library supports. Revision 8, 2017-07-20.
    24)
      tag=default page=4096 ram=2048 patience=120
      unpack "$repository/sys-img/android/x86_64-24_r08.zip" \
        c122b69f70a229186314ec9a6f7abedcc7a6ff7ed52cb6fdce0d4f1585c09f92 \
        "$sdk/system-images/android-24/$tag/x86_64"
      ;;
    *) die "no image for API $1" ;;
  esac
}

# avd <api>: a phone of 411 x 914 logical pixels. Few device pixels, because
# the CPU draws them.
avd() {
  local dir=$ANDROID_AVD_HOME/api$1.avd
  rm -rf "$dir"
  mkdir -p "$dir"
  printf 'avd.ini.encoding=UTF-8\npath=%s\ntarget=android-%s\n' "$dir" "$1" \
    >"$ANDROID_AVD_HOME/api$1.ini"
  cat >"$dir/config.ini" <<CONFIG
AvdId=api$1
abi.type=x86_64
disk.dataPartition.size=2G
hw.cpu.arch=x86_64
hw.cpu.ncore=4
hw.keyboard=no
hw.lcd.density=280
hw.lcd.height=1600
hw.lcd.width=720
hw.mainKeys=no
hw.ramSize=$ram
image.sysdir.1=system-images/android-$1/$tag/x86_64/
tag.id=$tag
CONFIG
}

adb() { timeout 60 "$ADB" "$@"; }
prop() { adb shell getprop "$1" | tr -d '\r'; }
# device <command>: one that can be repeated, because adb on API 24 now and
# then ends with code 255 and no error.
device() {
  for _ in 1 2 3; do
    if adb shell "$@"; then return; fi
    sleep 1
  done
  return 1
}

# boot <api>: within $patience seconds, or 1.
boot() {
  # swiftshader, not swangle or lavapipe: both ended the emulator with an
  # illegal instruction on an AMD virtual machine.
  ANDROID_HOME=$sdk "$sdk/emulator/emulator" -avd "api$1" -port "$port" -gpu swiftshader \
    -no-window -no-audio -no-boot-anim -no-snapshot -no-metrics -show-kernel \
    -camera-back none -camera-front none >"$out/api$1/emulator.log" 2>&1 &
  emulator=$!
  local end=$((SECONDS + patience))
  while ((SECONDS < end)); do
    kill -0 "$emulator" 2>/dev/null || break
    # The status bar comes after "boot completed", and resizes the app.
    if [[ "$(prop sys.boot_completed 2>/dev/null)" == 1 ]] &&
      [[ "$(adb shell dumpsys window windows 2>/dev/null)" == *" StatusBar}"* ]]; then
      return
    fi
    sleep 2
  done
  tail -n 40 "$out/api$1/emulator.log" >&2
  return 1
}

stop() {
  [[ -n "${emulator:-}" ]] || return 0
  kill "$emulator" 2>/dev/null || true
  wait "$emulator" 2>/dev/null || true
  emulator=
}
trap stop EXIT

# drive <log dir>: the tests, which take about a minute. 124 if they hang.
drive() {
  local status=0
  (cd "$app" && SHOTS=$1 timeout -k 10 240 flutter --verbose drive --no-pub \
    --profile -d "$ANDROID_SERIAL" --use-application-binary "$out/app.apk" \
    --driver test_driver/touch_test.dart) >"$1/flutter.txt" 2>&1 || status=$?
  if [[ "$status" == 0 ]]; then
    command grep -o '+[0-9]*: All tests passed!' "$1/flutter.txt" || status=1
  else
    tail -n 200 "$1/flutter.txt"
  fi
  return "$status"
}

run() {
  local api=$1 log=$out/api$1
  rm -rf "$log"
  mkdir -p "$log"
  image "$api"
  avd "$api"
  echo "::group::API $api: boot"
  if ! boot "$api"; then
    # Seen once in CI, on API 24. Nothing of ours runs before it.
    echo "::warning::the emulator of API $api did not boot; its log is emulator-hung.txt"
    stop
    mv "$log/emulator.log" "$log/emulator-hung.txt"
    avd "$api"
    boot "$api" || die "the emulator of API $api did not boot"
  fi
  if [[ "$page" == 16384 ]]; then
    # Without this Android would hide a library that is not aligned to 16 KB.
    # adbd can refuse it right after the boot.
    for ((i = 0; i < 10; i++)); do
      if adb root >/dev/null; then break; fi
      sleep 2
    done
    adb wait-for-device
    device setprop bionic.linker.16kb.app_compat.enabled false
    device setprop pm.16kb.app_compat.disabled true
    # With Japanese among its languages (Android 13 and later have them per
    # app) the app must get a field in which a keyboard composes.
    adb install -t "$out/app.apk" >/dev/null
    device cmd locale set-app-locales "$package" --locales en-US,ja-JP
    export INPUT_TYPE=0x800b1 # TYPE_TEXT_VARIATION_FILTER
  else
    export INPUT_TYPE=0x80091 # TYPE_TEXT_VARIATION_VISIBLE_PASSWORD
  fi
  # A slow runner makes system apps "not respond", and their dialog would
  # take the touches.
  device settings put global hide_error_dialogs 1
  device input keyevent KEYCODE_WAKEUP
  device wm dismiss-keyguard
  echo "Android $(prop ro.build.version.release), pages of $page bytes"
  [[ "$api" == 24 || "$(adb shell getconf PAGE_SIZE | tr -d '\r')" == "$page" ]] ||
    die "API $api has pages of another size"
  echo "::endgroup::"

  local status=0
  drive "$log" || status=$?
  if [[ "$status" == 124 ]]; then
    # Seen once in CI, on API 24: Flutter stopped before installing the app,
    # with no command of its own running. A test that fails is not repeated.
    echo "::warning::flutter drive hung on API $api; its log is flutter-hung.txt"
    mv "$log/flutter.txt" "$log/flutter-hung.txt"
    status=0
    drive "$log" || status=$?
  fi
  adb logcat -d >"$log/logcat.txt" || true
  command grep -m1 "Impeller rendering backend" "$log/logcat.txt" || true
  stop
  return "$status"
}

export ANDROID_AVD_HOME=$cache/avd
mkdir -p "$sdk" "$ANDROID_AVD_HOME" "$out"
unpack "$repository/emulator-linux_x64-16970787.zip" \
  a4405349d8a9c52136ab7861e5331dc40e85574bd91cb8889a298a2ff4c52e26 \
  "$sdk/emulator" # 37.3.10, 2026-11-19
# The emulator only takes a folder with these two as an SDK.
ln -sfn "$ANDROID_HOME/platform-tools" "$sdk/platform-tools"
ln -sfn "$ANDROID_HOME/platforms" "$sdk/platforms"

mobile_app "$root" "$app" "$name" android "  flutter_driver:
    sdk: flutter
  ghostty_dart:
  ghostty_dart_flutter:
  test:"
mkdir -p "$app/test_driver"
cp "$root/benchmarks/widget/test_driver/touch_app.dart" "$app/lib/main.dart"
cp "$root/benchmarks/widget/test_driver/touch_test.dart" "$app/test_driver/"
(cd "$app" && flutter build apk --profile --target-platform android-x64)
cp "$app/build/app/outputs/flutter-apk/app-profile.apk" "$out/app.apk"

for api in "$@"; do run "$api"; done
