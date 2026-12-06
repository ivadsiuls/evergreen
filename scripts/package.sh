#!/bin/sh
# Builds a portable Evergreen tarball: dist/evergreen-<version>-x86_64.tar.gz.
# Qt is bundled with linuxdeploy, so the result only needs glibc and the usual
# desktop libraries (X11, Wayland, fontconfig) from the host. Run it on an old
# distribution (the release workflow uses Debian 12) so the glibc it links
# against is old enough for SteamOS and most other distributions.
set -eu

version=${1:?usage: scripts/package.sh <version>}
root=$(cd "$(dirname "$0")/.." && pwd)
build="$root/build"
appdir="$build/evergreen"
tools="$build/tools"

cd "$root"
make all

rm -rf "$appdir"
mkdir -p "$tools" "$root/dist"
install -Dm755 evergreen "$appdir/usr/bin/evergreen"
install -Dm755 native/input-filter.so "$appdir/usr/lib/evergreen/input-filter.so"
install -Dm644 assets/evergreen.desktop "$appdir/usr/share/applications/evergreen.desktop"
install -Dm644 assets/evergreen.svg "$appdir/usr/share/icons/hicolor/scalable/apps/evergreen.svg"

base=https://github.com/linuxdeploy
for tool in linuxdeploy/releases/download/continuous/linuxdeploy-x86_64.AppImage \
	linuxdeploy-plugin-qt/releases/download/continuous/linuxdeploy-plugin-qt-x86_64.AppImage; do
	file="$tools/${tool##*/}"
	[ -x "$file" ] || { curl -fsSL -o "$file" "$base/$tool" && chmod +x "$file"; }
done

# CI containers have no FUSE, so the tools extract themselves instead of mounting
export APPIMAGE_EXTRACT_AND_RUN=1
export QMAKE=${QMAKE:-/usr/lib/qt6/bin/qmake}
# The logo is an SVG loaded at runtime, so linuxdeploy can't see that it needs the SVG plugin
export EXTRA_QT_MODULES=svg
export EXTRA_PLATFORM_PLUGINS="libqwayland-generic.so;libqwayland-egl.so"
"$tools/linuxdeploy-x86_64.AppImage" --appdir "$appdir" --plugin qt
# linuxdeploy copied the input filter's libSDL3 next to it, but the filter must
# use the SDL rosemary loads, which rosemary's own library path provides
rm -f "$appdir"/usr/lib/libSDL3.so*

tarball="$root/dist/evergreen-$version-x86_64.tar.gz"
tar -C "$build" -czf "$tarball" evergreen
(cd "$root/dist" && sha256sum "${tarball##*/}" > "${tarball##*/}.sha256")
echo "$tarball"
