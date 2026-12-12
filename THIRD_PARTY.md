# Third-party components

QuickPlus source code is distributed under the MIT license. Third-party files retain their upstream license terms.

- [mpv v0.39.0 public headers](https://github.com/mpv-player/mpv/tree/v0.39.0/libmpv) are in `ThirdParty/mpv`. Each header contains its ISC notice.
- [Lucide](https://github.com/lucide-icons/lucide) icons are in `Resources/Icons`. See [the ISC and Feather MIT notices](Resources/Icons/LICENSE) and [the 0.468.0 notice](Resources/Icons/LICENSE-0.468.0).

## Local media runtime

The Git repository contains no compiled runtime. The build script takes an existing ARM64 [libmpv](https://github.com/mpv-player/mpv) distribution and copies its dependency closure into the local app. The default source is a locally installed [IINA](https://github.com/iina/iina) bundle. This includes [FFmpeg](https://ffmpeg.org/) libraries. The runtime has separate licenses that depend on its build configuration. Review [mpv licensing](https://github.com/mpv-player/mpv/blob/master/Copyright), [FFmpeg licensing](https://ffmpeg.org/legal.html) and the actual dependencies, notices and corresponding source requirements before distributing any binaries.
