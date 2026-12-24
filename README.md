<div align="center">
  <img src="docs/icon.png" width="88" height="88" alt="">
  <h1>iTouchCage</h1>
  <p><strong>为外接妙控板过滤边缘误触</strong></p>
  <p>掌根贴着边缘，中间两指照常滚动。双指沿边滑动，还能调亮度和音量。</p>
  <p>
    <a href="https://github.com/rickyfu0625-cell/iTouchCage/releases/download/v2.8.0/iTouchCage-2.8.0-macOS-universal.zip"><strong>下载 2.8.0 通用版 ↓</strong></a>
    &nbsp; · &nbsp; <a href="https://github.com/rickyfu0625-cell/iTouchCage/releases/latest">更新说明</a>
    &nbsp; · &nbsp; <a href="docs/Privacy.md">隐私说明</a>
    &nbsp; · &nbsp; <a href="docs/English.md">English</a>
  </p>
  <p><sub>macOS 13 及以上 · Apple 芯片与 Intel · 外接 Magic Trackpad · 简体中文界面</sub></p>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/settings-dark.png">
    <img src="docs/settings-light.png" width="760" alt="四边设置环绕触控板预览。左侧 15% 调亮度，右侧 15% 调音量，上下沿为 0%。中间显示两个实时触点。">
  </picture>
</div>

## 第一次使用

1. **连接外接妙控板。** 解压下载的 ZIP，把 `iTouchCage.app` 放进「应用程序」。升级时先从菜单栏退出旧版，再替换原位置的应用。
2. **允许过滤。** 打开应用，点击「打开授权设置…」。确认信任后，在「系统设置 → 隐私与安全」的「辅助功能」或「系统与 App 保护覆盖」中允许 iTouchCage。[了解这项权限](https://support.apple.com/zh-cn/guide/mac-help/mh43185/mac)
3. **试一下边缘。** 看到「正在过滤」后，用一根手指分别在边缘和中间滑动。预览会显示触点，指针只在中间跟随。按掌根的位置调整对应边的宽度。

关闭窗口后，应用仍在菜单栏运行。重新打开应用即可回到设置。右上角的齿轮里可以开启「登录时自动启动」。

> GitHub 下载包采用临时签名，未经 Developer ID 签名和 Apple 公证。如果 macOS 提示无法验证开发者，请先核实来源，参阅 [Apple 的安全打开说明](https://support.apple.com/zh-cn/102445)。

<details>
<summary>校验下载文件</summary>

把 [SHA256SUMS.txt](https://github.com/rickyfu0625-cell/iTouchCage/releases/download/v2.8.0/SHA256SUMS.txt) 和同一版本的 ZIP 放在同一目录。在该目录中运行以下命令，看到 `OK` 表示下载文件与发布的校验值一致。

```sh
shasum -a 256 -c SHA256SUMS.txt
```

</details>

## 四条边，分别设置

在预览四周或菜单栏的「边缘双指调节」里，每条边都可以选择**亮度、音量或仅防误触**。橙色表示亮度，蓝色表示音量，灰色只防误触。也可以用「常用组合」一次切换两条边。

| 位置 | 初次安装 | 双指沿边滑动 |
| --- | --- | --- |
| 左侧 | 15% · 主屏亮度 | ↑ 增加，↓ 减少 |
| 右侧 | 15% · 输出音量 | ↑ 增加，↓ 减少 |
| 上沿（靠键盘） | 0% · 正常响应 | → 增加，← 减少 |
| 下沿（靠身体） | 0% · 正常响应 | → 增加，← 减少 |

两指都从同一条边起滑才会调节，屏幕下方会短暂显示百分比。从中间滑入不会触发。手指离开这条边、抬起一指或加入第三个触点时，调节结束。四个角归左右两侧。

- **只想防误触**，关闭左下角的「双指调节」。各边宽度和功能选择都会保留。
- **想让某条边恢复正常**，把宽度调到 0%。每条边可设为 0%–40%。给宽度为 0% 的边指定亮度或音量时，宽度会变为 15%。升级保留已有宽度。
- **想临时停用全部功能**，点「暂停过滤」。再点「开始过滤」即可恢复。

## 原来的手势还能用吗？

| 手势 | 过滤开启时 |
| --- | --- |
| 在过滤区轻点、单指移动或双指滚动 | 拦截误点、指针移动和页面滚动。已设置的双指调节仍可用 |
| 掌根压在边缘，中间两指滚动 | 保留系统滚动方向、速度和惯性 |
| 三指从边缘拖进中间 | 三指全部进入中间后开始拖移 |
| 三指从中间拖到边缘 | 任一指越界即暂停，三指都回来即可继续，无须抬手 |

三指拖移需要先在 macOS 中启用。应用只处理第一块识别到的外接妙控板，内置触控板、鼠标和无法确认来源的输入会放行。硬件仍能感应边缘触点。应用不会补造系统未发出的滚动事件，也不接管缩放、旋转或桌面切换。

## 常见问题

<details>
<summary>更新后一直显示「等待系统授权」</summary>

先确认权限列表中允许的是刚安装的版本。如果旧条目已开启但仍在等待，移除旧条目，再添加并允许当前安装的 `iTouchCage.app`。是否能沿用上一次授权由 macOS 决定。

</details>

<details>
<summary>妙控板已连接，应用仍在等待设备</summary>

点右上角齿轮，选择「重新识别」。蓝牙名称可以自定义。应用使用 macOS 的非公开多点触控和显示器接口，系统更新可能影响兼容性。

</details>

<details>
<summary>能防误触，但调不了亮度或音量</summary>

确认边缘宽度大于 0%，已选择对应功能，并开启「双指调节」和齿轮中的「同时过滤边缘的光标移动和滚动」。

亮度跟随主屏。主屏是外接屏且只有一台可明确识别的外接显示器时，应用还会尝试通过 DDC/CI 调节硬件亮度。请检查显示器和转接器是否支持。音量跟随当前输出设备，静音时不会自动解除静音。切换设备后请重新落指。

</details>

## 隐私与许可

触点和事件计数只在内存中处理。应用不监听键盘、不录屏、不保存触控轨迹，也不发送网络请求。[查看隐私说明](docs/Privacy.md)

源码按 [PolyForm Noncommercial 1.0.0](LICENSE) 公开。**未经另行授权，不得商用。** 使用、修改和分发须遵守许可条款。

<details>
<summary>从源码构建与测试</summary>

安装 Xcode 命令行工具并登录 Mac 桌面后，在仓库根目录运行以下命令。

```sh
sh Tests/run.sh
sh Scripts/build.sh
sh Scripts/package.sh
```

通用应用、ZIP 和校验文件位于 `build/`。测试使用模拟输入、模拟音量和亮度设备及离屏设置窗口，无需触控板或系统控制权限。实机验证使用 Apple 芯片 Mac 和外接妙控板，Intel 版已核对架构和签名。

有 Apple Development 证书时，可用 `sh Scripts/build.sh --local` 构建固定签名的自用版，输出到 `Local/Signed/`。如有多个签名身份，可用 `ITC_SIGN_IDENTITY` 指定。若 `~/Applications/iTouchCage.app` 已有 Apple 签名，脚本会用已安装版的签名要求校验新包。建议后续构建沿用同一签名身份和安装位置。固定签名版不进入默认打包流程。

</details>
