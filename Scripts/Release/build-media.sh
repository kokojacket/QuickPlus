#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
shasum -a 256 -c SHA256SUMS
mkdir build prefix tools
for name in dav1d fast_float freetype fribidi harfbuzz libass libplacebo mpv ffmpeg716 vulkan; do
    mkdir "$name"
    tar xf "archives/$name.tar.gz" -C "$name" --strip-components=1
done
mkdir pkgconf
tar xf archives/pkgconf.tar.xz -C pkgconf --strip-components=1
(cd pkgconf && ./configure --prefix="$PWD/../tools" --disable-shared && make -j4 && make install)
ln -s pkgconf tools/bin/pkg-config
cp -R fast_float/include libplacebo/3rdparty/fast_float/
cp -R vulkan/include libplacebo/3rdparty/Vulkan-Headers/
export PATH="$PWD/tools/bin:$PATH"
export PREFIX="$PWD/prefix"
export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig"
export PKG_CONFIG_LIBDIR="$PKG_CONFIG_PATH"
export MACOSX_DEPLOYMENT_TARGET=14.0
export CFLAGS="-ffile-prefix-map=$PWD=. -O2"
export CXXFLAGS="$CFLAGS"
compile_library() {
    local project=$1
    shift
    meson setup "build/$project" "$project" --prefix="$PREFIX" --buildtype=release \
      -Ddefault_library=shared -Dauto_features=disabled --wrap-mode=nodownload "$@"
    ninja -j4 -C "build/$project" install
}
compile_library dav1d -Denable_tools=false -Denable_tests=false
compile_library fribidi -Ddocs=false -Dtests=false -Dbin=false
compile_library freetype
compile_library harfbuzz -Dtests=disabled -Ddocs=disabled -Dutilities=disabled
compile_library libass -Dcoretext=enabled
compile_library libplacebo -Ddemos=false
(
    cd ffmpeg716
    ./configure --prefix="$PREFIX" --enable-shared --disable-static --disable-doc \
        --disable-programs --disable-debug --disable-autodetect --disable-network \
        --disable-encoders --disable-muxers --disable-devices --disable-postproc \
        --enable-libdav1d --enable-videotoolbox --enable-audiotoolbox --enable-zlib \
        --disable-metal --extra-cflags="$CFLAGS" --install-name-dir=@rpath
    sed -i '' "s|$PREFIX|PREFIX|g;s|$(dirname "$PREFIX")|BUILD_ROOT|g" config.h
    make -j6
    make install
)
meson setup build/production mpv --prefix=/opt/quickplus --buildtype=release \
  -Ddefault_library=shared -Dauto_features=disabled --wrap-mode=nodownload \
  -Dgpl=false -Dcplayer=false -Dlibmpv=true -Dcoreaudio=enabled -Diconv=enabled \
  -Dzlib=enabled -Dlua=disabled -Dgl=disabled
ninja -j6 -C build/production
cp build/production/libmpv.2.dylib "$PREFIX/lib/"
python3 normalize.py
