# Third-party components

QuickPlus source code is distributed under the MIT license. Third-party files retain their upstream license terms.

- [mpv v0.39.0 public headers](https://github.com/mpv-player/mpv/tree/v0.39.0/libmpv) are in `ThirdParty/mpv`. Each header contains its ISC notice.
- [Lucide](https://github.com/lucide-icons/lucide) icons are in `Resources/Icons`. See [the ISC and Feather MIT notices](Resources/Icons/LICENSE) and [the 0.468.0 notice](Resources/Icons/LICENSE-0.468.0).

## Local media runtime

The Git repository contains no compiled runtime. The build script takes an existing ARM64 [libmpv](https://github.com/mpv-player/mpv) distribution and copies its dependency closure into the local app. The default source is a locally installed [IINA](https://github.com/iina/iina) bundle. This includes [FFmpeg](https://ffmpeg.org/) libraries. The runtime has separate licenses that depend on its build configuration. Review [mpv licensing](https://github.com/mpv-player/mpv/blob/master/Copyright), [FFmpeg licensing](https://ffmpeg.org/legal.html) and the actual dependencies, notices and corresponding source requirements before distributing any binaries.

## QuickPlus 0.9.1 Apple Silicon disk image

The downloadable build uses a dedicated local-file runtime built from source. It dynamically links libmpv 0.40.0 (GPL-only components disabled), FFmpeg 7.1.6 (LGPL configuration), libplacebo 7.349.0, dav1d 1.5.1, libass 0.17.4, FreeType 2.13.3, FriBidi 1.0.16 and HarfBuzz 10.4.0. The build also uses fast_float 6.1.1 and Vulkan Headers 1.3.290. The FFmpeg build disables networking, encoding and muxing. See the app's Resources/Notices folder for the copyright and license texts.

Portions of this software are copyright © The FreeType Project (www.freetype.org). All rights reserved.

[Download the corresponding media sources, license notices and build scripts](https://github.com/kokojacket/QuickPlus/releases/download/v0.9.1/QuickPlus-0.9.1-MediaSources.tar.gz). The application source is available [at the release tag](https://github.com/kokojacket/QuickPlus/tree/v0.9.1). Build instructions in the media source archive explain how to substitute or relink compatible modified libraries.
