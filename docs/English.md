# iTouchCage

iTouchCage is a macOS menu bar utility for an external Magic Trackpad. If you rest your palms near the corners while typing, you can still scroll with two fingers in the center.

**[Download the latest release](https://github.com/rickyfu0625-cell/iTouchCage/releases/latest)** · [简体中文](../README.md) · [License](../LICENSE)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="settings-dark.png">
  <img src="settings-light.png" width="612" alt="Two fingers scrolling in the center while a palm rests in the orange strip.">
</picture>

## Getting started

1. Connect your external Magic Trackpad. Download the universal app ZIP from Releases, unzip it and move `iTouchCage.app` to Applications.
2. Open the app and select **打开授权设置…**. Grant the app Accessibility access in System Settings only if you trust it to control your Mac. [Apple’s guide to Accessibility access](https://support.apple.com/guide/mac-help/mh43185/mac)
3. Adjust the four sliders for the left, right, top and bottom edges. Each goes from 0% to 40%. The default is 20% on each side and 0% at the top and bottom. The image uses example values.
4. Leave **同时过滤边缘的光标移动和滚动** selected for movement and scroll filtering. The second checkbox, **登录时自动启动**, controls launch at login. Closing the window leaves the menu bar icon available. Select **暂停过滤** to pause or **退出 iTouchCage** to quit.

Orange strips show the filtered areas. An outlined contact is excluded from the center gesture. A resting palm at an edge can coexist with native two-finger scrolling and momentum in the center. During a three-finger drag, moving any of the three fingers out of bounds pauses the drag. Bring all three back to continue. A drag can also start after moving in from a strip.

## Compatibility and privacy

The universal build targets macOS 13 or later on arm64 and x86_64. Hardware testing used an Apple silicon Mac and an external Magic Trackpad. The app interface is in Simplified Chinese. The download is ad hoc signed and has not been notarized by Apple. Verify the source and consult [Apple’s guide to opening apps safely](https://support.apple.com/102445) if macOS cannot verify the developer.

The app filters pointer, button and scrolling events from the first recognized external Magic Trackpad. Starting with 2.7.1, it checks the connection, vendor and trackpad type, so you can keep a custom Bluetooth name. It leaves built-in trackpads, mice and unrecognized input alone. It does not change hardware sensitivity, synthesize missing scroll gestures, or control pinch, rotation and desktop switching. Private macOS multitouch interfaces may change with system updates.

The app does not listen for keystrokes, capture the screen, store touch traces or send network requests. Preferences stay on the Mac. Contact and event counts live in memory. Use the menu bar to pause or quit at any time.

## Build from source

Run in a macOS graphical login session with the Xcode command-line tools installed. Tests use synthetic in-memory events and an off-screen AppKit window. They do not require the trackpad or Accessibility access.

```sh
sh Tests/run.sh
sh Scripts/build.sh
sh Scripts/package.sh
```

The app, ZIP and SHA-256 file are written to `build/`. To verify a downloaded ZIP, place it beside the matching `SHA256SUMS.txt` and run `shasum -a 256 -c SHA256SUMS.txt`.

## License

Source available under [PolyForm Noncommercial 1.0.0](../LICENSE). Commercial use requires separate permission. See the license for permitted uses, modifications, redistribution and notice requirements.
