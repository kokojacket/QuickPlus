# Contributing to QuickPlus

Build the app with `./build.sh` on an Apple Silicon Mac. The output stays in `.build`. Quit any other running copy before trying Finder shortcuts.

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
