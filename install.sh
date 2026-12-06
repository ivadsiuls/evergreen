#!/bin/sh
# Installs Evergreen, and rosemary if it isn't installed, into ~/.local. No root needed.
#
#   curl -fsSL https://raw.githubusercontent.com/ivadsiuls/evergreen/main/install.sh | sh
#
# Run it again to update Evergreen. Set EVERGREEN_SKIP_PLAYER=1 to skip downloading the Player.
set -eu

bin="$HOME/.local/bin"
opt="$HOME/.local/opt"
share="$HOME/.local/share"

say() {
	printf '\033[1;32m==>\033[0m %s\n' "$*"
}

die() {
	printf '\033[1;31merror:\033[0m %s\n' "$*" >&2
	exit 1
}

[ "$(uname -s)" = Linux ] || die "Evergreen only runs on Linux"
[ "$(uname -m)" = x86_64 ] || die "Evergreen only has x86_64 builds"
for tool in curl tar sha256sum; do
	command -v "$tool" > /dev/null || die "$tool is required"
done

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$bin" "$opt" "$share/applications" "$share/icons/hicolor/scalable/apps"

# Follows the /releases/latest redirect instead of using the API, which rate-limits anonymous use
latest_tag() {
	curl -fsSLI -o /dev/null -w '%{url_effective}' "https://github.com/$1/releases/latest" | sed 's|.*/tag/||'
}

# download <repo> <tag> <asset> <sums file>: fetches a release asset and checks it against the sums file
download() {
	say "Downloading $3"
	curl -fL --progress-bar -o "$tmp/$3" "https://github.com/$1/releases/download/$2/$3"
	curl -fsSL -o "$tmp/sums" "https://github.com/$1/releases/download/$2/$4"
	(cd "$tmp" && grep " $3\$" sums | sha256sum -c --quiet -) || die "checksum mismatch for $3"
}

if command -v rosemary > /dev/null || [ -x "$bin/rosemary" ]; then
	say "rosemary is already installed, skipping it"
else
	tag=$(latest_tag microlift/rosemary)
	version=${tag#v}
	asset="rosemary-steam-tool-$version-x86_64.tar.gz"
	download microlift/rosemary "$tag" "$asset" SHA256SUMS
	say "Installing rosemary $version"
	rm -rf "$opt/rosemary-$version" "$tmp/Rosemary"
	tar -xzf "$tmp/$asset" -C "$tmp"
	mv "$tmp/Rosemary" "$opt/rosemary-$version"
	ln -sf "$opt/rosemary-$version/bin/rosemary" "$bin/rosemary"
fi

tag=$(latest_tag ivadsiuls/evergreen)
version=${tag#v}
asset="evergreen-$version-x86_64.tar.gz"
download ivadsiuls/evergreen "$tag" "$asset" "$asset.sha256"
say "Installing Evergreen $version"
rm -rf "$opt/evergreen" "$tmp/evergreen"
tar -xzf "$tmp/$asset" -C "$tmp"
mv "$tmp/evergreen" "$opt/evergreen"
ln -sf "$opt/evergreen/usr/bin/evergreen" "$bin/evergreen"
cp "$opt/evergreen/usr/share/icons/hicolor/scalable/apps/evergreen.svg" "$share/icons/hicolor/scalable/apps/"
# Desktop sessions often leave ~/.local/bin off PATH, so point the launcher at the binary directly
sed "s|^Exec=evergreen|Exec=$bin/evergreen|" "$opt/evergreen/usr/share/applications/evergreen.desktop" \
	> "$share/applications/evergreen.desktop"

say "Registering roblox:// and roblox-player: links"
if command -v xdg-mime > /dev/null; then
	xdg-mime default evergreen.desktop x-scheme-handler/roblox-player x-scheme-handler/roblox
fi
if command -v update-desktop-database > /dev/null; then
	update-desktop-database "$share/applications" 2> /dev/null || true
fi

if [ "${EVERGREEN_SKIP_PLAYER:-}" != 1 ]; then
	say "Installing the Roblox Player"
	PATH="$bin:$PATH" "$bin/evergreen" install
fi

say "Done. Start Evergreen from your app menu, or press Play on roblox.com."
case ":$PATH:" in
	*":$bin:"*) ;;
	*) say "To run evergreen from a terminal, add $bin to your PATH." ;;
esac
