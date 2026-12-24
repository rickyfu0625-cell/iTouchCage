# iTouchCage

iTouchCage is a macOS menu bar utility for an external Magic Trackpad. If you rest your palms near the corners while typing, you can still scroll with two fingers in the center.

**[Download the latest release](https://github.com/rickyfu0625-cell/iTouchCage/releases/latest)** · [简体中文](../README.md) · [License](../LICENSE)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="settings-dark.png">
  <img src="settings-light.png" width="760" alt="The amber left strip adjusts brightness. The blue right strip adjusts volume. Two contacts are visible in the center.">
</picture>

## Getting started

1. Connect your external Magic Trackpad. Download the universal app ZIP from Releases, unzip it and move `iTouchCage.app` to Applications.
2. Open the app and select **打开授权设置…**. Grant the app Accessibility access in System Settings only if you trust it to control your Mac. [Apple’s guide to Accessibility access](https://support.apple.com/guide/mac-help/mh43185/mac)
3. Adjust the four sliders from 0% to 40%. A width of 0% disables both filtering and adjustments on that edge. New installations of 2.8.0 use 15% on the left and right and 0% at the top and bottom. Upgrades retain existing widths.
4. Open the gear menu to rescan for the trackpad or set **登录时自动启动** to launch at login. Keep **同时过滤边缘的光标移动和滚动** selected for motion filtering and edge gestures. Closing the window leaves the utility running in the menu bar. Select **暂停过滤** to pause both functions or **退出 iTouchCage** to quit.

## Two-finger adjustments

Place both fingers together on the same edge and slide along it. On the left and right, slide up to increase and down to decrease. On the top and bottom, slide right to increase and left to decrease. The side strips include the corners. Starting in the center, using a single finger or adding a third contact prevents activation. Leaving the strip, lifting a finger or switching outputs ends the adjustment.

Use the four menus around the preview or **边缘双指调节** in the menu bar. Choose **亮度** for main display brightness (amber), **音量** for output volume (blue) or **仅防误触** for filtering alone (gray). **常用组合** offers presets, including volume on both the top and bottom. Assigning an adjustment to an edge with zero width sets that edge to 15%. Switching **双指调节** off keeps the widths and assignments and leaves filtering active.

An on-screen indicator briefly shows the new level or a device message. Volume changes use the default output and respect mute. Brightness uses the main display's system controls where available. When a single external main display can be identified unambiguously, the app can also use DDC/CI hardware brightness. Compatibility depends on the display, adapter and audio output.

An outlined contact is excluded from the center gesture. A resting palm at an edge can coexist with native two-finger scrolling and momentum in the center. During a three-finger drag, moving any of the three fingers out of bounds pauses the drag. Bring all three back to continue. A drag can also start after moving in from a strip.

## Compatibility and privacy

The universal build targets macOS 13 or later on arm64 and x86_64. Hardware testing used an Apple silicon Mac and an external Magic Trackpad. The app interface is in Simplified Chinese. The download is ad hoc signed and has not been notarized by Apple. Verify the source and consult [Apple’s guide to opening apps safely](https://support.apple.com/102445) if macOS cannot verify the developer.

The app filters pointer, button and scrolling events from the first recognized external Magic Trackpad. Starting with 2.7.1, it checks the connection, vendor and trackpad type, so you can keep a custom Bluetooth name. It leaves built-in trackpads, mice and unrecognized input alone. It does not change hardware sensitivity, synthesize missing scroll gestures, or control pinch, rotation and desktop switching. Private macOS multitouch interfaces may change with system updates.

The app does not listen for keystrokes, capture the screen, store touch traces or send network requests. Preferences stay on the Mac. Contact and event counts live in memory. Use the menu bar to pause or quit at any time.

## Build from source

Run in a macOS graphical login session with the Xcode command-line tools installed. Tests use synthetic events, mock brightness and audio devices and an off-screen AppKit window. They do not require the trackpad or Accessibility access.

```sh
sh Tests/run.sh
sh Scripts/build.sh
sh Scripts/package.sh
```

The app, ZIP and SHA-256 file are written to `build/`. To verify a downloaded ZIP, place it beside the matching `SHA256SUMS.txt` and run `shasum -a 256 -c SHA256SUMS.txt`.

For personal use, run `sh Scripts/build.sh --local` with an Apple Development identity. Use `ITC_SIGN_IDENTITY` to select one if needed. The script writes to `Local/Signed/` and checks the designated requirement of an existing Apple-signed copy in `~/Applications`. Keep the same signing identity and install location for updates. macOS decides whether permission carries over and may prompt again when first switching signatures. Local signed builds are excluded from the default packaging process.

## License

Source available under [PolyForm Noncommercial 1.0.0](../LICENSE). Commercial use requires separate permission. See the license for permitted uses, modifications, redistribution and notice requirements.
