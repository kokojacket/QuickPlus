# Contributing to QuickPlus

Build the app with `./build.sh` on an Apple Silicon Mac. The output stays in `.build`. Quit any other running copy before trying Finder shortcuts.

## Build locally

Use the Xcode command line tools, Python 3 and a compatible libmpv distribution. The default developer build imports the runtime from a local IINA installation in Applications (tested with 1.4.4).

```bash
git clone https://github.com/kokojacket/QuickPlus.git
cd QuickPlus
./build.sh
./verify.sh
open .build/QuickPlus.app
```

To build with the release runtime, extract [MediaSources](https://github.com/kokojacket/QuickPlus/releases/download/v0.7.0/QuickPlus-0.7.0-MediaSources.tar.gz), follow its README, then set `MPV_FRAMEWORKS` to the absolute path of `MediaSources/prefix/lib` and `MEDIA_NOTICES` to `MediaSources/Notices` before running the commands above. The archive includes the original tarballs and checksums for the [build recipe](Scripts/Release/build-media.sh). Use a fresh source directory for each build.

The app is ad hoc signed. Rebuilding may require granting Accessibility access again. To create the drag-and-drop disk image after building the release variant, use dmgbuild 1.6.5 from the repository root:

```bash
dmgbuild -s Scripts/Release/dmg.py QuickPlus .build/QuickPlus.dmg
hdiutil verify .build/QuickPlus.dmg
```

## Source map

| Path | Responsibility |
| --- | --- |
| `Sources/FinderAccess.swift`, `Sources/FinderSession.swift` | Accessibility queries, keyboard events and selection changes |
| `Sources/Video.swift`, `Sources/Playback.swift`, `Sources/Engine.c` | Native compatibility checks, playback clock and libmpv rendering |
| `Sources/Controller.swift`, `Sources/PreviewViews.swift`, `Sources/PreviewWindow.swift` | Menu bar, playback controls and window transitions |
| `Sources/ThumbnailManager.swift`, `Sources/Thumbnails.swift` | Visible-file sampling, custom icons and undo |
| `Scripts/runtime.py` | Collect and sign the ARM64 dependency tree |

## Checks

Run `./verify.sh` to check the app signature, bundle metadata, CPU architecture and library references. Pass absolute paths to local samples to test decoding and playback progress with silent audio. The media test exits without enabling Finder integration or changing icons.

```bash
./verify.sh "$PWD/sample-h264.mp4" "$PWD/sample-vp9.mp4"
```

For a Finder smoke test, use disposable copies in a local folder. Include a native video, a VP9 MP4 and a file with an existing custom icon.

1. Open a VP9 file with Space. Check the first frames, pause, seek and resume.
2. Click a different video, then use the arrows. Check that the preview follows selection without replaying the opening transition.
3. Close with Space and confirm Finder retains the selection. Repeat starting with a native file.
4. Check that thumbnails appear when files scroll into view. Compare file hashes, modification times and the pre-existing icon before and after undo. Undo applies to all matching QuickPlus records for the current user, so use an isolated test account when testing that action.

Keep private footage, personal paths, generated icon records, runtime libraries and app bundles out of commits. Include the macOS version, architecture and steps to reproduce when reporting a bug.
