# Android emulators for CI

Checked on 2026-12-25, to test touch, the soft keyboard and rotation of `ghostty_dart_flutter` on every pull request (issue #66). The result is `mise run test:android` (`tool/test_android.sh`).

## What there is

| Option | State | For us |
|---|---|---|
| [Android Emulator](https://developer.android.com/studio/releases/emulator) (Google) | 37.3.10 stable, 2026-11-19 | **Used.** Flutter's own CI runs it too (`.ci.yaml` at 3.50.4: API 36 stable, API 37 "unstable") |
| [`android emulator`](https://developer.android.com/tools/agents/android-cli/commands/emulator_create) (Google's Android CLI, 1.1, December 2026) | Google's docs prefer it over the `emulator` command, which they call deprecated | Creates a device from a profile only: no choice of API level, image or renderer. Revisit when it has them |
| [Gradle managed devices with ATD images](https://developer.android.com/studio/test/gradle-managed-devices) (Google) | Images up to API 37.2 | ATD images have no keyboard (LatinIME) and no SystemUI, and the devices run Gradle's instrumented tests, not `flutter drive` |
| [`ReactiveCircus/android-emulator-runner`](https://github.com/ReactiveCircus/android-emulator-runner) (community) | 2.38.0, 2026-07-05; the usual choice, dart-lang uses it | Installs the newest emulator and image revision, with nothing pinned by hash, and exists only inside GitHub Actions |
| [Cuttlefish](https://github.com/google/android-cuttlefish) (Google) | 1.60.2, 2026-12-17 | For developing Android itself; host packages with services |
| [redroid](https://github.com/remote-android/redroid-doc), [docker-android](https://github.com/budtmo/docker-android), Waydroid (community) | Active | redroid and Waydroid need no KVM, which we have; docker-android wraps Google's emulator |

## What decided the details

- **KVM.** GitHub's standard Linux runners have it since [2024-04-02](https://github.blog/changelog/2024-04-02-github-actions-hardware-accelerated-android-virtualization-now-available/), after a udev rule that opens `/dev/kvm`.
- **API 36 with 16 KB pages.** Google Play stops accepting updates of apps that do not support them on [2027-02-01](https://developer.android.com/guide/practices/page-sizes). Android runs an app with a library that is not aligned in a compatibility mode, so the script turns that mode off.
- **API 24** is the oldest that the prebuilt library supports.
- **`-gpu swiftshader`.** On an AMD virtual machine (Proxmox, nested KVM) the emulator ended with an illegal instruction as soon as the app drew with `swangle` or `lavapipe`, and never with `swiftshader`. Its known problem is another: Impeller's gradients crash it in Flutter 3.50.4 ([flutter#197912](https://github.com/flutter/flutter/issues/197912), fixed on 2026-12-16 for a later release). The terminal draws no gradients.
- **Pins.** Google's index gives only sha1. The script has the sha256 of files whose sha1 matched the index on 2026-12-25.

## What the first runs showed

- **A bug of ours.** `adb shell input` on API 24 sends pointers of kind `unknown`, and so does Android's Voice Access (a comment in Flutter's `scroll_configuration.dart` says so). The widget took them for a mouse, so a drag selected text instead of scrolling.
- **What makes such a test fail now and then.** Each of these was found in the log or the screenshot of a failed run:
  - The status bar can come after "boot completed", and resizes the app: the script waits for its window.
  - The splash screen covers the app for a while after the first layout, and takes the touches: the tests wait until its window is gone (`Splash Screen …`, or `Starting …` on API 24). An app that comes back is covered by a picture of itself in the same way (`SnapshotStartingWindow …`).
  - Going to the background took 3 seconds once, and the test gave it 2: it now waits for the app's lifecycle state, on the way out and on the way back.
  - The keyboard reports its height while it slides in: the tests wait until it stands still before they tap a letter.
  - `adb root` can be refused right after the boot: the script insists.
  - `adb shell` on API 24 can end with code 255 and no error, after the whole output or after none. It came once in CI and in 4 of 658 commands on a loaded machine here, and then not once in nearly 7,000 more. So each command of the tests prints its own exit code, a reading without one is taken again, and the expectation that follows judges a touch.
  - Maven Central answered one CI run with 429 (too many requests): the job now caches what Gradle downloads.
  - A fling on a busy machine: `adb shell input` then sends its touches more than 40 ms apart, and for Flutter that finger had stopped. The test tries up to 5 times. With the CPU at more than twice its capacity that was not always enough on API 24.
- **Boot times here:** 10 s for API 24, about 3 minutes for API 36 (nested KVM, 6 virtual cores). The six tests take about 25 s.
- **A hang, not explained.** One CI run of two stopped on API 24 before `flutter drive` installed the app, with no `adb` command of its own left running, until the job's time limit. Six cold boots here, on four cores, did not repeat it. The script now stops `flutter drive` after 4 minutes, keeps its verbose log, and tries once more; a test that fails is never repeated.
