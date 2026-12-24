<div align="center">
  <img src="icon.png" width="88" height="88" alt="">
  <h1>iTouchCage</h1>
  <p><strong>Edge protection for an external Magic Trackpad</strong></p>
  <p>Rest a palm on the edge and scroll in the center. Slide two fingers along an edge to adjust brightness or volume.</p>
  <p>
    <a href="https://github.com/rickyfu0625-cell/iTouchCage/releases/download/v2.8.0/iTouchCage-2.8.0-macOS-universal.zip"><strong>Download 2.8.0 for Mac ↓</strong></a>
    &nbsp; · &nbsp; <a href="https://github.com/rickyfu0625-cell/iTouchCage/releases/latest">Release notes</a>
    &nbsp; · &nbsp; <a href="Privacy.md#privacy">Privacy</a>
    &nbsp; · &nbsp; <a href="../README.md">简体中文</a>
  </p>
  <p><sub>macOS 13 or later · Apple silicon and Intel · External Magic Trackpad · Simplified Chinese interface</sub></p>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="settings-dark.png">
    <img src="settings-light.png" width="760" alt="The left 15% controls brightness and the right 15% controls volume. The top and bottom are set to 0%. Two touches appear in the center.">
  </picture>
</div>

## Get started

1. **Connect your Magic Trackpad.** Unzip the download and move `iTouchCage.app` to Applications. To upgrade, quit the old copy from the menu bar before replacing it in the same location.
2. **Allow filtering.** Open the app and choose **打开授权设置…**. Grant access in System Settings under Privacy & Security only if you trust the app to control your Mac. [Apple’s guide to Accessibility access](https://support.apple.com/guide/mac-help/mh43185/mac)
3. **Try the edges.** When the status reads **正在过滤**, slide one finger along an edge and then in the center. The preview shows both touches. Only the center movement should move the pointer. Adjust each strip to fit where your palms rest.

Closing the window leaves the utility running in the menu bar. Reopen the app to see settings. Choose the gear and **登录时自动启动** to launch at login.

> The GitHub ZIP uses an ad hoc signature and has no Developer ID signature or Apple notarization. If macOS cannot verify the developer, check the source and read [Apple’s guide to opening apps safely](https://support.apple.com/102445).

<details>
<summary>Verify the download</summary>

Place [SHA256SUMS.txt](https://github.com/rickyfu0625-cell/iTouchCage/releases/download/v2.8.0/SHA256SUMS.txt) and the matching ZIP in the same folder. Run this command there and check for `OK`.

```sh
shasum -a 256 -c SHA256SUMS.txt
```

</details>

## Configure each edge

Use the controls around the preview or **边缘双指调节** in the menu bar. Each edge can control **亮度** (brightness, amber) or **音量** (volume, blue), or use **仅防误触** (protection only, gray). **常用组合** offers presets for pairs of edges.

| Edge | Fresh install | Two-finger direction |
| --- | --- | --- |
| Left | 15% · Main display brightness | ↑ Increase, ↓ decrease |
| Right | 15% · Output volume | ↑ Increase, ↓ decrease |
| Top, near the keyboard | 0% · Normal input | When enabled, → increase, ← decrease |
| Bottom, near you | 0% · Normal input | When enabled, → increase, ← decrease |

Start with both fingers on the same edge. A percentage briefly appears on screen. Moving in from the center cannot trigger an adjustment. Moving off the strip, lifting either finger or adding a third contact ends it. The side strips include the corners.

- **Keep filtering only.** Turn off **双指调节**. Your widths and assignments are preserved.
- **Restore normal input on an edge.** Set its width to 0%. Each slider goes up to 40%. Assigning an adjustment to a zero-width edge sets it to 15%. Upgrades retain existing widths.
- **Pause everything.** Select **暂停过滤** to stop filtering and adjustments. Select **开始过滤** to resume.

## How gestures work

A protected edge blocks accidental clicks, pointer movement and page scrolling. With your palm resting on an edge, two fingers in the center can still scroll with native direction, speed and momentum.

If three-finger drag is enabled in macOS, a drag starts once all three fingers enter the center. It pauses as soon as one crosses a boundary and resumes when all three return, without lifting.

The app filters the first recognized external Magic Trackpad. It leaves built-in trackpads, mice and unidentified input alone. The hardware can still sense touches anywhere. The app does not synthesize missing scroll events or take over pinch, rotation or desktop switching.

## Troubleshooting

<details>
<summary>Waiting for permission after an update</summary>

Check that Privacy & Security lists the installed copy. If the old entry is already enabled and the app still shows **等待系统授权**, remove that entry and add the new copy. macOS decides whether permission carries over.

</details>

<details>
<summary>Trackpad connected but not detected</summary>

Open the gear menu and choose **重新识别** to rescan. Custom Bluetooth names are supported. The app uses private macOS multitouch and display interfaces that may change with system updates.

</details>

<details>
<summary>Filtering works, but brightness or volume does not change</summary>

Check for a nonzero width and an assigned action. Enable **双指调节** in the main window and **同时过滤边缘的光标移动和滚动** in the gear menu.

Brightness follows the main display. If the main display is the only external monitor and it can be identified unambiguously, the app can also try DDC/CI hardware control. Check the monitor and adapter for support. Volume follows the current output and respects mute. Lift both fingers and start again after an output change.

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

The universal app, ZIP and checksum are written to `build/`. Tests use in-memory input, simulated brightness and audio devices and an off-screen window. They do not require a trackpad or Accessibility access. Hardware testing used an Apple silicon Mac and an external Magic Trackpad. The Intel slice was checked for architecture and signature.

For a personal build, run `sh Scripts/build.sh --local` with an Apple Development identity. Use `ITC_SIGN_IDENTITY` to select one if needed. The script writes to `Local/Signed/` and checks the designated requirement of an existing Apple-signed copy in `~/Applications`. Keep the same identity and install location for updates. Local signed builds are excluded from default packaging.

</details>
