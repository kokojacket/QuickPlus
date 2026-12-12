# QuickPlus

在 macOS 访达中选中视频、按空格，就能预览系统无法解码的文件，包括使用 VP9 编码的 MP4。

QuickPlus 是一个用 Swift、AppKit 和 libmpv 编写的菜单栏应用。系统能播放的视频默认交给原生 Quick Look。增强预览窗口会跟随访达选区，支持连续浏览、跳转、调速和片段循环。

[English](README.en.md) · [构建](#本地构建) · [缩略图与撤销](#缩略图与撤销) · [参与开发](CONTRIBUTING.md)

## 本地构建

当前提供源码。已验证环境为 Apple Silicon、macOS 27.0.1、Swift 6.4、Python 3 和 IINA 1.4.4。其他环境尚未验证。

1. 安装 Xcode Command Line Tools、Python 3，将 [IINA](https://iina.io/) 放到「应用程序」文件夹。
2. 在终端运行以下命令。

```bash
git clone https://github.com/kokojacket/QuickPlus.git
cd QuickPlus
./build.sh
./verify.sh
open .build/QuickPlus.app
```

构建时从本机 IINA 提取 libmpv 和所需的 ARM64 动态库。也可以设置 `MPV_FRAMEWORKS`，指定包含 `libmpv.2.dylib` 及其同目录 `@rpath` 依赖的文件夹。生成的应用自带播放库，运行时无需启动或保留 IINA。

如需长期使用，建议在授权前把 `.build/QuickPlus.app` 移到「应用程序」。本地构建使用临时签名，重新编译后可能需要重新授权。请只运行一个 QuickPlus 实例。

## 首次使用

在菜单栏选择「启用访达空格预览…」，前往「系统设置 → 隐私与安全性 → 辅助功能」启用 QuickPlus。需要通过 AppleScript 读取选区时，macOS 可能会请求允许控制访达。仅用菜单栏「打开视频…」可直接预览单个视频。

| 操作 | 效果 |
| --- | --- |
| 在访达选中一个视频并按空格 | 打开预览，再按一次关闭 |
| 单击其他视频或按方向键 | 跟随选区切换，复用增强预览窗口 |
| 移动鼠标 | 显示音量、进度和播放速度 |
| 单击或双击画面 | 暂停或继续、切换全屏 |
| 按 Esc | 关闭预览 |

在菜单栏勾选「所有视频均使用增强预览」，也能用 QuickPlus 打开系统原本支持的视频。全屏或单独打开文件时，方向键按文件名切换同目录的视频。

## 缩略图与撤销

**「浏览时补齐视频缩略图」默认开启。** 如果不希望修改文件元数据，请在授予辅助功能权限前取消勾选。

浏览访达时，QuickPlus 检查当前可见的视频，并为系统无法解码的本地视频提取画面。缩略图保存为 Finder 自定义图标，会写入文件扩展属性，占用额外空间，可能随文件同步。视频数据本身保持不变。已有自定义图标、资源分支、只读文件、网络卷和识别出的云端占位文件会被跳过。

- **停止生成**：取消勾选「浏览时补齐视频缩略图」。已生成的图标会保留。
- **撤销**：选择「停止生成并移除 QuickPlus 缩略图」。只处理能访问并且图标仍与本机记录匹配的文件。需要清理外接磁盘时请先连接磁盘。
- **卸载**：如需移除图标，先撤销，再退出并删除应用。撤销记录位于 `~/Library/Application Support/QuickPlus/Icons`，包含文件位置、书签和图标摘要。删除这些记录后将无法自动撤销。

## 许可

QuickPlus 自有代码使用 [MIT 许可](LICENSE)。图标、mpv 头文件和本机构建时打包的播放库各自适用上游许可，详见[第三方组件](THIRD_PARTY.md)。
