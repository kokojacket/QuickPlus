# QuickPlus

Press Space in Finder to preview videos that macOS cannot decode, including VP9 in MP4. QuickPlus is a Swift and AppKit menu bar app powered by libmpv. Supported videos open in native Quick Look by default.

[中文](README.md) · [Contributing](CONTRIBUTING.md) · [Third-party components](THIRD_PARTY.md)

## Build

Tested on Apple Silicon with macOS 27.0.1, Swift 6.4, Python 3 and IINA 1.4.4. Install the Xcode Command Line Tools, Python 3 and [IINA](https://iina.io/) in Applications.

```bash
git clone https://github.com/kokojacket/QuickPlus.git
cd QuickPlus
./build.sh
./verify.sh
open .build/QuickPlus.app
```

The build copies ARM64 libraries from the installed IINA bundle. Alternatively, set `MPV_FRAMEWORKS` to a directory containing `libmpv.2.dylib` with its flat `@rpath` dependency tree. The resulting app is self-contained. For regular use, move it to Applications before granting permissions. Local builds are ad hoc signed, so macOS may ask for permission again after a rebuild.

## Use

The interface is in Chinese. Choose **启用访达空格预览…** in the menu bar and grant Accessibility access in System Settings → Privacy & Security. QuickPlus uses a keyboard event tap for Finder shortcuts. macOS may also ask for Automation access to Finder if the app falls back to AppleScript to read a selection. **打开视频…** opens an individual video without the Finder shortcut.

Select one video and press Space. Click another file or use the arrow keys to switch. Move the pointer to reveal controls, click to pause, double-click for full screen, or press Space or Escape to close. **所有视频均使用增强预览** routes all videos through QuickPlus.

## File metadata

**Automatic thumbnails are enabled by default.** Uncheck **浏览时补齐视频缩略图** before granting Accessibility access to avoid file metadata changes.

QuickPlus extracts frames from visible local videos that the system cannot decode. It writes Finder custom icons using extended attributes. These consume space and may sync with the files. The video stream remains unchanged. QuickPlus skips existing custom icons, resource forks, read-only files, network volumes and recognized cloud placeholders.

To undo changes, reconnect any relevant drives and choose **停止生成并移除 QuickPlus 缩略图** before uninstalling. This disables generation and clears matching icons on accessible files. Keep the records under `~/Library/Application Support/QuickPlus/Icons` until then. They contain file locations, bookmarks and icon digests.

QuickPlus source is [MIT licensed](LICENSE). See [third-party notices](THIRD_PARTY.md) before redistributing binaries.
