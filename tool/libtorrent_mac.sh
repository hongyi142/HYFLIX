#!/usr/bin/env bash
# Builds the torrent engine for Apple and Intel Macs as one file that needs nothing else installed.
# Its maker's download is gone, so this takes its place. Needs Xcode, cmake and Boost's headers (brew install boost).
set -euo pipefail
cd "$(dirname "$0")/../packages/libtorrent_flutter"
export MACOSX_DEPLOYMENT_TARGET=10.15
work=$(mktemp -d) jobs=$(sysctl -n hw.ncpu)

fetch() { # url sha256
  curl -fsSL --retry 3 -o "$work/src.tar.gz" "$1"
  echo "$2  $work/src.tar.gz" | shasum -a 256 -c -
  tar -xzf "$work/src.tar.gz" -C "$work"
}
fetch https://github.com/openssl/openssl/releases/download/openssl-3.5.10/openssl-3.5.10.tar.gz 809c73022dfbda5dc7c6c6908cb838d59cbbace61c02f4e6b5cbf0b3c456ca03
fetch https://github.com/arvidn/libtorrent/releases/download/v2.0.16/libtorrent-rasterbar-2.0.16.tar.gz 8463b8d786141c3923dbf54ab34e5c3312af9913b591239cb0e30f66ead34b9b

# OpenSSL builds one kind of Mac at a time.
for arch in arm64 x86_64; do
  mkdir "$work/ssl-$arch"
  (cd "$work/ssl-$arch" && "$work/openssl-3.5.10/Configure" "darwin64-$arch-cc" no-shared no-tests no-apps no-docs --prefix="$work/$arch" --libdir=lib >/dev/null && make -j"$jobs" >/dev/null && make install_sw >/dev/null)
done
mkdir -p "$work/ssl/lib"
cp -R "$work/arm64/include" "$work/ssl/"
for lib in ssl crypto; do lipo -create "$work"/{arm64,x86_64}/lib/lib$lib.a -output "$work/ssl/lib/lib$lib.a"; done

both=(-DCMAKE_BUILD_TYPE=Release "-DCMAKE_OSX_ARCHITECTURES=arm64;x86_64" -DCMAKE_OSX_DEPLOYMENT_TARGET=$MACOSX_DEPLOYMENT_TARGET -DOPENSSL_ROOT_DIR="$work/ssl" -DOPENSSL_USE_STATIC_LIBS=TRUE)
cmake -S "$work/libtorrent-rasterbar-2.0.16" -B "$work/lt" "${both[@]}" -DBUILD_SHARED_LIBS=OFF -Dencryption=ON -DCMAKE_CXX_STANDARD=17 -DCMAKE_INSTALL_PREFIX="$work/out"
cmake --build "$work/lt" --parallel "$jobs"
cmake --install "$work/lt" >/dev/null
cmake -S src -B "$work/bridge" "${both[@]}" -DCMAKE_PREFIX_PATH="$work/out"
cmake --build "$work/bridge" --parallel "$jobs"

lib=$work/bridge/liblibtorrent_flutter.dylib
strip -x "$lib"
codesign --force --sign - "$lib"
cp "$lib" macos/
otool -L "$lib"
rm -rf "$work"
