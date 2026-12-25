# The iOS simulator in CI

Checked on 2026-12-25, to run `ghostty_dart_flutter` on iOS for the first time (issue #66). The result is `mise run test:ios` (`tool/test_ios.sh`), the counterpart of `test:android` ([2026-12-25-android-emulator.md](2026-12-25-android-emulator.md)).

## How it works

- **XCUITest, which comes with Xcode, touches the app** through the system and presses the keys of iOS's own keyboard. Nothing is downloaded. Flutter's template has a target of unit tests (`RunnerTests`), and the script turns it into one of UI tests with three edits to the generated project.
- **The app says what happened over HTTP** on 127.0.0.1, because the simulator shares the computer's network and XCUITest is written in Swift. Android's test asks through `flutter_driver`, which has no counterpart in Swift.
- **A simulator of its own**, created and deleted by the script, with the newest iOS of the Xcode in use (iOS 26.5 with Xcode 26.6 on `macos-latest`, [runner image 20261215.0569.1](https://github.com/actions/runner-images/blob/main/images/macos/macos-26-arm64-Readme.md)).
- **Debug mode.** Flutter has no profile or release build for the simulator, so its speed says nothing.
- **Semantics are always on** in the simulator (`FlutterViewController.mm`, 3.50.4), so these tests also run with the view's semantics tree.
- **Cost: none.** Standard runners are free in public repositories, macOS included ([GitHub's docs](https://docs.github.com/en/billing/concepts/product-billing/github-actions)). The job takes about 11 minutes, of which the tests are 2 to 3.

## What the first runs showed

- **A bug of ours: Return was sent twice.** With the action "newline" Flutter's iOS side reports the key as an action and also lets the line feed into the text (`shouldChangeTextInRange:replacementText:` in `FlutterTextInputPlugin.mm`, 3.50.4). The other platforms do only one of the two for a field that is not multiline. ADR 0011, amendment of 2026-12-25 on iOS.
- **Working from the start:** the Japanese keyboard (nothing is sent while it composes, and the chosen word arrives once), emoji, the published library, the layout around the notch and the home indicator, a slow drag, a fling, a long press with its handles, letters, Backspace (also held), rotation, and coming back from the background.
- **What made the tests fail without a fault of the widget:**
  - `press(forDuration:thenDragTo:withVelocity:)` at 2,000 points per second sends two touches in all, 165 ms apart: there is no velocity to go on with. `swipeDown(velocity: .fast)` sends one every 16 ms.
  - A busy simulator tells the app of a touch seconds after XCUITest is done with it, and with gaps of more than 40 ms, after which a finger does not fling for Flutter. So the tests wait until the app has seen the finger lift, and try the fling up to 5 times, as on Android.
  - The first keyboard shows an introduction to typing by sliding, over its keys, unless `DidShowContinuousPathIntroduction` is set.
  - iOS reads the list of keyboards when it boots, and the first boot of a new simulator drops what was written to its preferences before. `AppleKeyboards` alone changed nothing, even after another boot; with `AppleKeyboardsExpanded` and Japanese in `AppleLanguages` too, it did.
