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

To build with the release runtime, extract [MediaSources](https://github.com/kokojacket/QuickPlus/releases/download/v0.9.1/QuickPlus-0.9.1-MediaSources.tar.gz), follow its README, then set `MPV_FRAMEWORKS` to the absolute path of `MediaSources/prefix/lib` and `MEDIA_NOTICES` to `MediaSources/Notices` before running the commands above. The archive includes the original tarballs and checksums for the [build recipe](Scripts/Release/build-media.sh). Use a fresh source directory for each build.

The app is ad hoc signed. Rebuilding may require granting Accessibility access again. To create the drag-and-drop disk image after building the release variant, use dmgbuild 1.6.5 from the repository root:

```bash
dmgbuild -s Scripts/Release/dmg.py QuickPlus .build/QuickPlus.dmg
hdiutil verify .build/QuickPlus.dmg
```

## Source map

| Path | Responsibility |
| --- | --- |
| `Sources/FinderAccess.swift`, `Sources/FinderSession.swift` | Accessibility queries, keyboard events and selection changes |
| `Sources/Video.swift`, `Sources/Playback.swift`, `Sources/PlaybackSession.swift`, `Sources/TrackMenu.swift`, `Sources/Engine.c` | Native compatibility checks, playback clock and libmpv rendering |
| `Sources/Controller.swift`, `Sources/PreviewViews.swift`, `Sources/PreviewWindow.swift` | Menu bar, playback controls and window transitions |
| `Sources/ThumbnailManager.swift`, `Sources/Thumbnails.swift` | Visible-file sampling, custom icons and undo |
| `Sources/Updates.swift`, `Sources/SettingsUpdates.swift` | User-initiated update checks, verification and disk-image handoff |
| `Scripts/runtime.py` | Collect and sign the ARM64 dependency tree |

## Checks

Run `./verify.sh` to check the app signature, bundle metadata, CPU architecture and library references. Pass absolute paths to local samples to test decoding and playback progress with silent audio. The media test exits without enabling Finder integration or changing icons.

```bash
./verify.sh "$PWD/sample-h264.mp4" "$PWD/sample-vp9.mp4"
```

For the offscreen audio/video regression suite, build the app and run
`bash Tests/Media/run.sh`. It uses a local FFmpeg CLI with libx264, libvpx,
libmp3lame and libopus to generate short synthetic samples. The suite uses
a disposable bundle identifier and silent output; it never enables Finder
integration or opens a visible preview. Routing expectations for optional
codecs can vary on other macOS releases. The tests cannot verify physical
audio output or Finder's actual preview choice.

Run `bash Tests/LoginItem/run.sh` after building to test first-run registration,
opt-out, approval, errors and the Settings controls with a simulated service.
The test never changes macOS login items. For a read-only check, run
`/Applications/QuickPlus.app/Contents/MacOS/QuickPlus --login-item-status`.
Only copies installed in /Applications or ~/Applications request automatic
registration. A login item is never added by the diagnostic or media test.

Run `bash Tests/Updates/run.sh` after building to test update policy and the
offscreen Settings button with simulated transport and an intercepted open
action. The suite does not contact GitHub or mount a disk image.

For stable releases use the tag `vX.Y.Z`, the asset `QuickPlus-X.Y.Z-arm64.dmg`
and a matching `SHA256SUMS.txt` with one entry for the disk image. The check
compares three numeric version components, not the local build counter. When
both the GitHub digest and the manifest exist, both must agree. The official
latest-release redirect can supply the version if the API rate limit is hit;
in that path the manifest is required. The downloader caps disk images at
128 MiB. A silent installer would require a separate publisher trust and
signing design; the current updater only opens a quarantined disk image.

For a Finder smoke test, use disposable copies in a local folder. Include a native video, a VP9 MP4 and a file with an existing custom icon.

1. Open a VP9 file with Space. Check the first frames, pause, seek and resume.
2. Click a different video, then use the arrows. Check that the preview follows selection without replaying the opening transition.
3. Close with Space and confirm Finder retains the selection. Repeat starting with a native file.
4. Try supported WAV, unsupported WMA and a damaged Ogg file with the all-videos option on and off. Verify fallback in both directions, audio focus and volume. Check a silent H.264 MP4 and a video with embedded subtitles and two audio tracks.
5. Check that thumbnails appear when files scroll into view. Compare file hashes, modification times and the pre-existing icon before and after undo. Undo applies to all matching QuickPlus records for the current user, so use an isolated test account when testing that action.

Keep private footage, personal paths, generated icon records, runtime libraries and app bundles out of commits. Include the macOS version, architecture and steps to reproduce when reporting a bug.
