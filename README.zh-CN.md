<p align="center"><img src="docs/images/QuickPlus.png" width="104" alt="QuickPlus"></p>
<h1 align="center">QuickPlus</h1>
<p align="center">在访达里按空格，预览更多视频和音频。</p>
<p align="center"><a href="README.md">English</a> · <strong>简体中文</strong></p>

<p align="center"><a href="https://github.com/kokojacket/QuickPlus/releases/latest"><strong>下载最新版 QuickPlus · Apple 芯片版</strong></a></p>

<p align="center"><a href="https://github.com/kokojacket/QuickPlus/raw/refs/heads/main/docs/media/QuickPlus-Demo.mp4"><img width="960" alt="在访达中用空格打开 VP9 视频，单击或按方向键切换画面" src="docs/media/QuickPlus-Demo.webp"></a></p>

<p align="center"><a href="https://github.com/kokojacket/QuickPlus/raw/refs/heads/main/docs/media/QuickPlus-Demo.mp4">下载有声版 · 20 秒 · 1080p MP4</a></p>

QuickPlus 常驻 macOS 菜单栏。默认优先使用系统的快速查看。系统无法解码的视频或音频，例如部分 VP9 视频、WMA、WavPack 和 MKA 文件，可以交给 QuickPlus 预览。

## 下载安装

**适用于 Apple 芯片 Mac，系统要求 macOS 14 或更高版本。** 已在 macOS 27.0.1 测试。安装包内置播放库，无需编译，也无需安装 Homebrew 或其他播放器。

1. 在[最新发布页](https://github.com/kokojacket/QuickPlus/releases/latest)的 **Assets** 下下载 `.dmg` 文件，打开后把 **QuickPlus** 拖入 **Applications（应用程序）**。
2. 如果旧版正在运行，请先退出。打开「应用程序」中的 QuickPlus，点击菜单栏的胶片图标。
3. 选择「设置… → 权限 → 打开辅助功能设置…」，在系统设置中开启 QuickPlus。如果列表中没有 QuickPlus，请点「+」从「应用程序」添加。如系统询问是否允许控制访达，可允许它读取选区。也可以选择「打开视频或音频…」直接播放单个文件。

**登录时自动启动默认开启。** 从「应用程序」首次启动时，QuickPlus 会向 macOS 申请添加登录项。从未提供此选项的旧版升级时也会申请一次。若不需要，在「设置」中取消勾选「登录时自动启动」，以后重启或升级都不会重新开启。若显示「需系统批准」，可点「打开登录项…」前往系统设置。

> **首次打开**：应用采用本地临时签名，未经 Apple 公证，macOS 可能阻止启动。请用[同一发布页](https://github.com/kokojacket/QuickPlus/releases/latest) **Assets** 下的 `SHA256SUMS.txt` 核对安装包的 SHA-256 校验值。确认来源可信后，参考 [Apple 的安全打开说明](https://support.apple.com/zh-cn/102445) 操作。

## 快捷操作

![QuickPlus 正在预览 VP9 视频，画面上显示悬浮播放控件](docs/images/preview-zh-Hans.jpg)

| 操作 | 效果 |
| --- | --- |
| 在访达选中视频或音频，按空格 | 打开预览，再按空格或 Esc 关闭 |
| 单击另一个文件或按方向键 | 预览窗口跟随访达选区切换 |
| 移动鼠标 | 显示时间轴、音量和倍速控件 |
| 单击或双击画面 | 暂停或继续、切换全屏 |
| 点击标题栏的胶片按钮 | 设置片段循环；有多条音轨或内嵌字幕时可在这里切换 |

在「设置 → 视频与音频预览」中勾选「所有视频均使用增强预览」后，系统原本支持的视频也会用 QuickPlus 打开。全屏或单独打开文件时，方向键按文件名切换同目录的同类文件。

**音频始终优先使用系统预览。** QuickPlus 通过 AVFoundation 判断原生播放能力，并且只有在内置引擎确认能解码音频后才接手。系统版本、封装和编码都会影响结果。增强音频预览显示曲名、艺人（如有）、格式、采样率和时间轴；可以调节音量、倍速和播放位置。音频不会写入视频缩略图。

点击菜单栏的胶片图标，选择「设置…」，即可查看当前版本和构建号。在 QuickPlus 预览窗口中也可按 **⌘,** 打开设置。界面默认跟随系统，可手动选择简体中文、英语或日语，切换后立即生效。选择「跟随系统」即可恢复默认设置。

## 检查更新

在「设置」顶部点「检查更新…」，即可查询 GitHub 上 `kokojacket/QuickPlus` 的最新稳定版。不会在后台自动联网检查。发现新版后，点「下载并打开安装包」，QuickPlus 会核对 Apple 芯片版磁盘映像的 SHA-256，校验通过才交由 macOS 打开。请先退出 QuickPlus，再将新版拖入「应用程序」并确认替换。

SHA-256 只能确认文件与发布记录一致，不能代替发布者签名。当前版本采用临时签名，不会自动覆盖应用、修改权限或绕过系统安全检查。检查失败时可点「GitHub 发布页」手动查看。

## 缩略图与撤销

**「浏览时补齐视频缩略图」默认开启。** 如果不希望修改文件元数据，请在授予辅助功能权限前取消勾选。

浏览访达时，QuickPlus 为当前可见且缺少缩略图的本地视频提取画面，并将缩略图保存为 Finder 自定义图标。这会写入扩展属性，占用磁盘空间，也可能随文件同步。视频数据本身保持不变。已有自定义图标、资源分支、只读文件、网络卷和识别出的云端占位文件会跳过。

如果无法安全保存撤销记录，QuickPlus 会暂停补图，保留勾选状态并在菜单栏的设置项中标明暂停。请在「设置 → 缩略图」查看原因，处理后点「重试」。仅重启不会自动重试。

在「设置 → 缩略图」中取消勾选只会停止生成新图标。若要清除已有图标，请在卸载前连接相关磁盘，选择「停止生成并移除 QuickPlus 缩略图…」并确认。无法访问或图标已更改的文件会跳过。撤销记录位于 `~/Library/Application Support/QuickPlus/Icons`，包含文件位置、书签和图标摘要，请在完成撤销前保留。

## 参与开发

参阅[本地构建和测试指南](CONTRIBUTING.md)。QuickPlus 自有代码采用 [MIT 许可](LICENSE)，播放库和图标适用各自的[第三方许可](THIRD_PARTY.md)。
