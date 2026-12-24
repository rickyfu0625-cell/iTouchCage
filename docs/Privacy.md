# iTouchCage 隐私说明

适用于 iTouchCage 2.9.0 · [返回使用指南](../README.md) · [English](#privacy)

iTouchCage 在 Mac 本机完成防误触和沿边调节，无需账号。应用不发送网络请求，不含广告、第三方分析或崩溃上报服务。

## 为什么需要系统控制权限

当你正在别的应用里工作时，iTouchCage 需要判断哪些指针、点按、拖移和滚动事件来自内置触控板或外接妙控板的过滤区，并在事件到达目标应用前拦截误操作。系统控制权限范围较广，只在确认信任应用后再授权。

| 数据 | 用途 | 保留方式 |
| --- | --- | --- |
| 设备类型、连接方式、厂商标识、设备编号和多点触控编号 | 区分触控板和鼠标，向正在操作的触控板发送触感反馈 | 运行时使用，不写入应用偏好 |
| 触点位置、触点编号、时间、指针位置和事件来源 | 判断触点所在区域，处理手势和边缘误触 | 在内存中处理，不保存操作轨迹 |
| 当前输出设备、音量、静音状态和显示器亮度 | 识别调节手势时读取相应数值，沿边滑动达到阈值后才调整 | 应用不保存历史值，实际调节结果由系统或设备保留 |
| 拦截次数 | 在设置中显示本次过滤统计 | 仅在内存中计数 |
| 设备开关、边缘宽度、功能、手指数和触感偏好 | 下次启动时恢复设置 | 保存在这台 Mac 的应用偏好中 |

应用不记录按键，不读取剪贴板，不录屏，也不录音。双指调节时，应用可向 macOS 发送音量或亮度媒体键事件，发送前会检查修饰键以避免触发快捷键。单指调节直接更改设备数值。开启触感后，应用会向对应触控板请求一次敲击，不支持时回退到系统反馈。静音时向增加方向滑动会先尝试把音量调低，确认后解除静音。系统控制权限和登录项由 macOS 管理。

## 如何停止

- 在当前设备下选择「仅防误触」可停止亮度和音量调节。关闭当前设备的过滤开关可恢复该设备的原有操作。
- 点击「暂停全部」可停用事件拦截和调节。为了显示预览，应用仍会接收已识别触控板的触点。
- 关闭窗口后，应用仍在菜单栏运行。要停止接收触点，请从菜单栏选择「退出 iTouchCage」。如需长期停用，请先关闭「登录时自动启动」，并在系统设置的「隐私与安全」中撤销控制权限。

## 反馈问题时

GitHub 公开议题和评论可被他人查看。通常只需提供应用版本、macOS 大版本、连接方式和复现步骤。分享截图前，请遮挡个人姓名、用户名、设备名称、序列号、文件路径和其他窗口内容。请勿附上证书、密钥或完整的系统诊断包。

可查阅实现代码中的[设备与事件过滤](../Sources/Guard.m)、[亮度与音量](../Sources/LevelDevice.h)、[偏好设置](../Sources/EdgeSettings.h)和[启动与暂停](../Sources/App.h)。

---

## Privacy

Applies to iTouchCage 2.9.0 · [English guide](English.md)

iTouchCage works locally on your Mac. It requires no account, makes no network requests and includes no ads, analytics or third-party crash reporting.

System control permission lets the app intercept accidental pointer, click, drag and scroll events while you work in other apps. Device identifiers and connection details identify the built-in trackpad and external Magic Trackpad separately. Contact positions, timing, pointer locations, event sources and counters are processed in memory. The app does not save a touch history.

Edge adjustments use the current display brightness, audio output level and mute state. The app does not keep a history of these values. The system or device retains the resulting adjustment. Two-finger adjustments can send brightness and volume media keys after checking modifier flags to avoid shortcuts. One-finger gestures adjust the output directly. Increasing volume from mute first attempts to confirm a quiet output level. A temporary multitouch identifier routes haptic feedback to the active trackpad. The app falls back to the system performer when needed. The app does not log keystrokes, read the clipboard, capture the screen or record audio.

Device settings, widths, gesture assignments, finger counts and haptic preferences are saved in local preferences. macOS manages login items and permissions. Pausing disables filtering and adjustments while the live touch preview can still receive contacts. Closing the window leaves iTouchCage running. Quit from the menu bar to stop receiving touches. You can turn off launch at login and revoke access in System Settings.

GitHub issues and comments are public. Remove names, account details, device names, serial numbers, file paths and other windows from screenshots. Never attach credentials, certificates or full system diagnostic bundles.
