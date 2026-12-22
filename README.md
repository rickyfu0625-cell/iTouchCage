<img src="docs/icon.png" width="100" alt="iTouchCage 图标" align="right">

# iTouchCage

把手掌放在外接妙控板边缘，仍能用中间两指正常滚动。

iTouchCage 是一款 macOS 菜单栏工具。四条边可分别调整，适合将 Magic Trackpad 放在键盘下方、掌根容易压到触控板的场景。

**[下载最新版](https://github.com/rickyfu0625-cell/iTouchCage/releases/latest)** · [English](docs/English.md) · [许可条款](LICENSE)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/settings-dark.png">
  <img src="docs/settings-light.png" width="612" alt="设置示例。橙色为过滤区，中间两指正常滚动，右下角的空心圈代表已忽略的掌根。">
</picture>

## 怎么用

1. 连接外接 Magic Trackpad。下载 Release 中的 `macOS-universal.zip` 应用包，解压后将 `iTouchCage.app` 放进「应用程序」。
2. 打开应用，点击「打开授权设置…」。确认信任应用后，在系统设置的「隐私与安全」中允许 iTouchCage 控制本机。面板名称随系统版本而异，可能显示为「辅助功能」或「系统与 App 保护覆盖」。[Apple 权限说明](https://support.apple.com/zh-cn/guide/mac-help/mh43185/mac)
3. 看到「正在过滤」后，在触控板上移动手指。橙色区表示过滤范围，空心圈表示手势中被忽略的边缘触点。四个滑块均可调至 0%–40%，设为 0% 即关闭该边的过滤。
4. 保留「同时过滤边缘的光标移动和滚动」的勾选即可使用完整过滤。关闭窗口后工具仍在菜单栏运行，点击图标可暂停、退出，或选择登录时自动启动。

全新安装默认左右各 20%，上下各 0%。截图使用示例设置。上沿是靠近键盘的一边，下沿是靠近身体的一边。

| 手势 | 应用如何处理 |
| --- | --- |
| 边缘轻点、单指移动、双指滚动 | 拦截来自过滤区的误操作 |
| 掌根压住边缘，中间两指滑动 | 保留原生滚动方向、速度和惯性 |
| 三指从边缘移入 | 三指都进入中间后开始拖移 |
| 三指从中间移出 | 任一拖移手指越界即暂停，全部回来可继续，无须重新落指 |

## 下载与兼容性

构建目标为 macOS 13 及以上，应用包包含 Apple 芯片和 Intel 两种架构。实机验证环境为 Apple 芯片 Mac 和外接 Magic Trackpad。应用界面为简体中文。

发布包采用本地临时签名，未做 Apple 开发者 ID 签名或公证。macOS 可能会提示无法验证开发者。请先核实来源，参阅 [Apple 的安全打开说明](https://support.apple.com/zh-cn/102445)，也可自行从源码构建。下载应用 ZIP 和同一版本的 `SHA256SUMS.txt` 后，可在两者所在目录校验文件完整性。

```sh
shasum -a 256 -c SHA256SUMS.txt
```

## 范围与隐私

- 只针对识别到的第一块外接 Magic Trackpad。内置触控板和其他鼠标不作为目标。无法确认来源时优先放行。
- 应用用触点位置判断系统鼠标和滚动事件是否通过。硬件仍会感应边缘。系统没有产生滚动时，应用不会自行合成滚动，也不接管系统缩放、旋转或桌面切换。
- 事件过滤需要系统控制权限。程序不监听键盘、不录屏、不保存触控轨迹、不发送网络请求。设置保存在本机，触点和事件计数仅在内存中处理。
- 程序使用 macOS 的非公开多点触控接口，系统更新可能影响兼容性。若设备断开可点「重新识别」。遇到异常可从菜单栏暂停或退出。替换应用后可能需要重新授权。

## 本地构建和测试

在装有 Xcode 命令行工具的 Mac 上，从仓库根目录运行以下命令。测试使用内存中的模拟事件和离屏设置窗口，需要图形登录会话。测试过程无需连接触控板、授权过滤或更改系统主题。

```sh
sh Tests/run.sh
sh Scripts/build.sh
sh Scripts/package.sh
```

产物位于 `build/`。构建脚本从源码绘制图标并生成通用应用，打包脚本会重新解压、验证签名并生成校验文件。

## 许可

源码公开，按 [PolyForm Noncommercial 1.0.0](LICENSE) 授权。可在许可范围内使用、修改和分发。**未经另行授权，不得商用。** 分发时请遵守协议中的通知要求。完整条款以仓库内的许可文本为准。
