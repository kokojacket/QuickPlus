<p align="center"><img src="docs/images/QuickPlus.png" width="104" alt="QuickPlus"></p>
<h1 align="center">QuickPlus</h1>
<p align="center">Press Space in Finder to preview more videos, including VP9 in MP4.</p>
<p align="center"><strong>English</strong> · <a href="README.zh-CN.md">简体中文</a></p>

<p align="center"><a href="https://github.com/kokojacket/QuickPlus/releases/download/v0.7.0/QuickPlus-0.7.0-arm64.dmg"><strong>Download QuickPlus 0.7.0 for Apple Silicon</strong></a> · <a href="https://github.com/kokojacket/QuickPlus/releases/latest">Release notes &amp; checksums</a></p>

<p align="center"><a href="https://github.com/kokojacket/QuickPlus/raw/refs/heads/main/docs/media/QuickPlus-Demo.mp4"><img width="960" alt="QuickPlus switches between portrait and square VP9 videos in Finder" src="docs/media/QuickPlus-Demo.webp"></a></p>

<p align="center"><a href="https://github.com/kokojacket/QuickPlus/raw/refs/heads/main/docs/media/QuickPlus-Demo.mp4">Download with sound · 20s · 1080p MP4</a></p>

QuickPlus is a macOS menu bar app. It keeps native Quick Look for videos macOS can play and opens other supported videos in a lightweight libmpv window. Click another video to switch without closing the preview.

## Install

**Apple Silicon · macOS 14 or later · English, Simplified Chinese and Japanese.** Tested on macOS 27.0.1. The DMG includes the playback libraries. No compiler, Homebrew or separate media player is required.

1. [Download the DMG](https://github.com/kokojacket/QuickPlus/releases/download/v0.7.0/QuickPlus-0.7.0-arm64.dmg), open it and drag **QuickPlus** into **Applications**.
2. Launch QuickPlus from Applications. Look for the filmstrip icon in the menu bar. Quit any earlier copy first.
3. Choose **Settings… → Permissions → Open Accessibility…** and enable QuickPlus. If the app is missing, use **+** to add it from Applications. If macOS asks for Automation access to Finder, allow it to read your selection. You can also use **Open Video…** without enabling the shortcut.

> **First launch:** This build is ad hoc signed and has not been notarized by Apple. macOS may block it. Verify the download against the [published SHA-256 checksums](https://github.com/kokojacket/QuickPlus/releases/download/v0.7.0/SHA256SUMS.txt). If you trust the app, follow [Apple’s instructions for opening a downloaded app](https://support.apple.com/en-us/102445).

## Browse and play

![QuickPlus previewing Valley Express, a VP9 video, with playback controls visible](docs/images/preview-en.jpg)

| Action | Result |
| --- | --- |
| Select one video and press Space | Open the preview. Press Space again or Esc to close. |
| Click another video or press an arrow key | Follow the Finder selection in the same enhanced preview window. |
| Move the pointer | Reveal the timeline, volume and speed controls. |
| Click or double-click the picture | Pause or resume, or enter full screen. |
| Use the filmstrip button | Mark the beginning and end of a section to loop. |

In **Settings → Video Preview**, choose **Use QuickPlus for All Videos** to override the default routing. In full screen or when opened outside Finder, arrow keys browse videos in filename order.

In the menu bar, choose **Settings…** to check the running version and build number. During a QuickPlus preview, press **⌘,** to open the same window. The interface follows macOS by default. Select English, Simplified Chinese or Japanese to switch immediately, or choose **Follow System** to remove the override.

## Thumbnails and file metadata

**Generate Missing Video Thumbnails is on by default.** Turn it off before granting Accessibility access if you want to avoid file metadata changes.

QuickPlus samples visible local videos missing a thumbnail, regardless of playback support. It saves each preview as a Finder custom icon in extended attributes. This consumes disk space and can sync with the file. The video stream stays unchanged. Existing custom icons, resource forks, read-only files, network volumes and recognized cloud placeholders are skipped.

If QuickPlus cannot safely record an undo, it pauses generation without changing your preference. The menu flags the pause. Open **Settings → Thumbnails** to review the reason and click **Retry** after addressing it. Relaunching alone does not retry.

To stop generating new thumbnails, uncheck **Generate Missing Video Thumbnails** in **Settings → Thumbnails**. To remove matching icons too, reconnect any relevant drives and select **Stop and Remove QuickPlus Thumbnails…** in the same section and confirm before uninstalling. QuickPlus skips files it cannot access or whose icons have changed. Keep the records under `~/Library/Application Support/QuickPlus/Icons` until then. They contain file locations, bookmarks and icon digests.

## Build and contribute

See [the build and test guide](CONTRIBUTING.md). QuickPlus source is [MIT licensed](LICENSE). The [media libraries and artwork](THIRD_PARTY.md) have separate license terms.
