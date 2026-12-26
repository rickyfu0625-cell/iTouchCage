<div align="center">
  <img src="icon.png" width="88" height="88" alt="">
  <h1>iTouchCage</h1>
  <p><strong>Edge protection for MacBook trackpads and Magic Trackpad</strong></p>
  <p>Rest a palm on the edge and scroll in the center. Slide one or two fingers along an edge to adjust brightness or volume.</p>
  <p>
    <a href="https://github.com/rickyfu0625-cell/iTouchCage/releases/latest"><strong>Download the latest Mac build ↓</strong></a>
    &nbsp; · &nbsp; <a href="Privacy.md#privacy">Privacy</a>
    &nbsp; · &nbsp; <a href="../README.md">简体中文</a>
  </p>
  <p><sub>macOS 13 or later · Apple silicon and Intel · Built-in and external trackpads · Simplified Chinese interface</sub></p>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="settings-dark.png">
    <img src="settings-light.png" width="760" alt="The left 15% controls brightness and the right 15% controls volume. The top and bottom are set to 0%. Two touches appear in the center.">
  </picture>
</div>

## Get started

1. **Install the app.** Unzip the download and move `iTouchCage.app` to Applications. To upgrade, quit the old copy from the menu bar before replacing it in the same location.
2. **Allow filtering.** Open the app and choose **打开授权设置…**. Grant access in System Settings under Privacy & Security only if you trust the app to control your Mac. [Apple’s guide to Accessibility access](https://support.apple.com/guide/mac-help/mh43185/mac)
3. **Try the edges.** Choose **内置** (built-in) or **外接** (external) and slide one finger along an edge and then in the center. The preview shows both touches. Only the center movement should move the pointer. Adjust each strip to fit where your palms rest.

Closing the window leaves the utility running in the menu bar. Reopen the app to see settings. Choose **⋯** and **登录时自动启动** to launch at login.

> The GitHub ZIP uses an ad hoc signature and has no Developer ID signature or Apple notarization. If macOS cannot verify the developer, check the source and read [Apple’s guide to opening apps safely](https://support.apple.com/102445).

<details>
<summary>Verify the download</summary>

Place [SHA256SUMS.txt](https://github.com/rickyfu0625-cell/iTouchCage/releases/latest/download/SHA256SUMS.txt) and the matching ZIP in the same folder. Run this command there and check for `OK`.

```sh
shasum -a 256 -c SHA256SUMS.txt
```

</details>

## Separate settings for each trackpad

Both trackpads can work at once. The selector at the top changes which settings you edit. The switch resets the selected trackpad to normal macOS input while off. The menu bar also offers **暂停全部** and **恢复全部** to pause and resume both.

Click any edge label or strip to set its width and action. Choose amber for brightness, blue for volume or gray for protection only. Presets are under **⋯ → 常用组合**.

| Edge | Built-in | External | Default action | Direction |
| --- | --- | --- | --- | --- |
| Left | 10% | 15% | Main display brightness | ↑ Increase, ↓ decrease |
| Right | 10% | 15% | Output volume | ↑ Increase, ↓ decrease |
| Top | 0% | 0% | Normal input | → Increase, ← decrease |
| Bottom | 0% | 0% | Normal input | → Increase, ← decrease |

- **Start anywhere on a strip.** Both fingers must start on the same edge in the default two-finger mode. Moving in from the center cannot trigger an adjustment. Lift and start again if you change the number of fingers or leave the strip. Side strips include the corners.
- **Pick a mode for each device.** Choose **单指** (one finger), **双指** (two fingers) or **仅防误触** (keep protection and remember assignments). Widths range from 0% to 40%. A zero-width edge allows normal input. Assigning a control to it sets the width to 15%. Upgrades preserve external settings.
- **Keep the pointer still.** During a one-finger adjustment, drifting into the center stops the adjustment. Lift and touch the center again to move the pointer.
- **Check the result.** Two-finger gestures prefer system indicators for volume and a single built-in display. One-finger gestures adjust the device directly and show a compact readout on macOS 26 and later. Direct external brightness and quiet unmuting may also use this readout.
- **Feel each step.** A successful change requests a single firm tap on the trackpad in use. Toggle feedback under **⋯**. Feedback depends on hardware and OS support. System click settings are unchanged.
- **At a limit.** Pushing past the maximum or minimum gives one tap and a brief on-screen message. Continuing in the same direction does not cause continuous vibration. Reverse to adjust immediately. If the message says **抬手再滑可继续调节**, lift and swipe again to continue past the per-gesture cap.

## How gestures work

A protected edge blocks accidental clicks, pointer movement and page scrolling. With your palm resting on an edge, two fingers in the center can still scroll with native direction, speed and momentum.

If three-finger drag is enabled in macOS, a drag starts once all three fingers enter the center. It pauses as soon as one crosses a boundary and resumes when all three return, without lifting.

The app supports one built-in trackpad and the first recognized external Magic Trackpad. Mice and unidentified input pass through. The hardware can still sense touches anywhere. The app does not synthesize missing scroll events or take over pinch, rotation or desktop switching.

## Troubleshooting

<details>
<summary>Waiting for permission after an update</summary>

Check that Privacy & Security lists the installed copy. If the old entry is already enabled and the app still shows **等待系统授权**, remove that entry and add the new copy. macOS decides whether permission carries over.

</details>

<details>
<summary>Trackpad connected but not detected</summary>

Open **⋯** and choose **重新识别触控板** to rescan. Custom Bluetooth names are supported. The app uses private macOS multitouch and display interfaces that may change with system updates.

</details>

<details>
<summary>Filtering works, but brightness or volume does not change</summary>

Check for a nonzero width and an assigned action. Choose **单指** or **双指** in the main window and enable **过滤边缘移动和滚动** under **⋯**.

Brightness follows the main display. If the main display is the only external monitor and it can be identified unambiguously, the app can also try DDC/CI hardware control. Check the monitor and adapter for support. Volume follows the current output. Increasing it while muted first sets and checks a quiet level of about 5% before clearing mute. Decreasing keeps mute on. Start again after an output change.

If you change the volume or brightness using the keyboard or Control Center during a gesture, the app stops that adjustment when it detects the change. Lift your fingers and swipe again to continue from the new level.

</details>

## Privacy and license

Touches and counters are processed in memory. The app does not monitor global keystrokes, capture the screen, store touch histories or make network requests. [Privacy details](Privacy.md#privacy)

Source is available under [PolyForm Noncommercial 1.0.0](../LICENSE). **Commercial use requires separate permission.** See the license for terms of use, modification and redistribution.

<details>
<summary>Build and test from source</summary>

Run the following commands in the repository root on a Mac with Xcode command-line tools and a graphical login session.

```sh
sh Tests/run.sh
sh Scripts/build.sh
sh Scripts/package.sh
```

The universal app, ZIP and checksum are written to `build/`. Tests use in-memory input, simulated brightness and audio devices and an off-screen window. They do not require a trackpad or Accessibility access. Verify physical gestures, macOS indicators and haptic feedback on the target hardware.

Run `sh Tests/run.sh --sanitize` to check for memory errors and undefined behavior. Run `sh Tests/run.sh --thread` separately to check for data races, including simultaneous input from both pads, settings changes and delayed feedback.

For a personal build, run `sh Scripts/build.sh --local` with an Apple Development identity. Use `ITC_SIGN_IDENTITY` to select one if needed. The script writes to `Local/Signed/` and checks the designated requirement of an existing Apple-signed copy in `~/Applications`. Keep the same identity and install location for updates. Local signed builds are excluded from default packaging.

</details>
