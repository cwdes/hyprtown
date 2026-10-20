#!/bin/bash
# Builds the world browser (DECISIONS 100): the Rust GDExtension and the browser host in browser/, against the CEF
# binary distribution from the official CEF builds (cef-builds.spotifycdn.com), and installs them with CEF's runtime
# files into addons/agora_browser/bin/linux/ (not committed). Without it the game runs as before and its screens say
# the browser isn't built.
#   tools/build_browser.sh            # fetch CEF if missing (checked against its SHA-1), build, install
#   tools/build_browser.sh --check    # also run the Rust tests
#   tools/build_browser.sh --clean    # remove the installed files (the CEF download and the Rust build stay cached)
# Needs Rust (cargo; https://rustup.rs, or `mise install rust`), a C toolchain (base-devel) and curl, bzip2, tar.
set -euo pipefail
cd "$(dirname "$0")/.."

# The CEF build the `cef` crate (browser/host/Cargo.toml, pinned) is generated against.
CEF_VERSION=154.0.34
CEF_ARCHIVE="cef_binary_154.0.34+g14c5a08+chromium-154.0.8037.98_linux64_minimal.tar.bz2"
CEF_SHA1=15c91ad767097217b2e82ba8b933fe30b134be69
CEF_CDN=https://cef-builds.spotifycdn.com

cache=${XDG_CACHE_HOME:-$HOME/.cache}/agora-browser
cef_root=$cache/cef
cef_dir=$cef_root/$CEF_VERSION/cef_linux_x86_64
out=addons/agora_browser/bin/linux

if [ "${1:-}" = "--clean" ]; then
	rm -rf "$out"
	echo "Removed $out"
	exit 0
fi

[ "$(uname -s)" = Linux ] && [ "$(uname -m)" = x86_64 ] || { echo "The world browser builds on Linux x86_64 only for now." >&2; exit 1; }

cargo=$(command -v cargo || true)
[ -z "$cargo" ] && [ -x "$HOME/.cargo/bin/cargo" ] && cargo=$HOME/.cargo/bin/cargo
[ -n "$cargo" ] || { echo "cargo not found: install Rust (https://rustup.rs, or: mise install rust)" >&2; exit 1; }
export PATH="$(dirname "$cargo"):$PATH"

# 1. CEF, once: the minimal distribution (libcef.so and its resources, headers), checked against the CDN's SHA-1.
if [ ! -f "$cef_dir/libcef.so" ]; then
	mkdir -p "$cef_root/$CEF_VERSION"
	archive=$cef_root/$CEF_VERSION/$CEF_ARCHIVE
	if [ ! -f "$archive" ] || [ "$(sha1sum "$archive" | cut -d' ' -f1)" != "$CEF_SHA1" ]; then
		echo "Fetching CEF $CEF_VERSION ($CEF_CDN) ..."
		curl -fL --retry 3 --progress-bar -o "$archive.part" "$CEF_CDN/${CEF_ARCHIVE//+/%2B}"
		mv "$archive.part" "$archive"
	fi
	got=$(sha1sum "$archive" | cut -d' ' -f1)
	[ "$got" = "$CEF_SHA1" ] || { echo "CEF archive checksum mismatch: $got, expected $CEF_SHA1" >&2; rm -f "$archive"; exit 1; }
	echo "Unpacking CEF ..."
	rm -rf "$cef_dir" "$cef_root/$CEF_VERSION/extract"
	mkdir -p "$cef_root/$CEF_VERSION/extract"
	tar -xjf "$archive" -C "$cef_root/$CEF_VERSION/extract"
	src=$(find "$cef_root/$CEF_VERSION/extract" -mindepth 1 -maxdepth 1 -type d | head -1)
	# The layout the cef-dll-sys crate expects: the runtime files and the headers side by side.
	mkdir -p "$cef_dir"
	cp -a "$src"/Release/. "$cef_dir"/
	cp -a "$src"/Resources/. "$cef_dir"/
	cp -a "$src"/include "$src"/libcef_dll "$src"/cmake "$src"/CMakeLists.txt "$src"/CREDITS.html "$cef_dir"/ 2>/dev/null || true
	printf '{\n  "type": "minimal",\n  "name": "%s",\n  "sha1": "%s"\n}' "$CEF_ARCHIVE" "$CEF_SHA1" > "$cef_dir/archive.json"
	rm -rf "$cef_root/$CEF_VERSION/extract"
fi

# 2. The extension and the host.
echo "Building (cargo, release) ..."
CEF_PATH=$cef_root cargo build --release --locked --manifest-path browser/Cargo.toml -p agora-browser -p agora-browser-host
if [ "${1:-}" = "--check" ]; then
	CEF_PATH=$cef_root cargo test --release --locked --manifest-path browser/Cargo.toml -p agora-browser-protocol
fi

# 3. Installed beside each other: the host finds libcef.so and CEF's resources next to itself, the extension finds the host.
target=browser/target/release
mkdir -p "$out"
install -m 755 "$target/libagora_browser.so" "$out/"
install -m 755 "$target/agora-browser-host" "$out/"
for f in libcef.so libvk_swiftshader.so libvulkan.so.1 vk_swiftshader_icd.json icudtl.dat v8_context_snapshot.bin \
		resources.pak chrome_100_percent.pak chrome_200_percent.pak libEGL.so libGLESv2.so CREDITS.html; do
	[ -e "$cef_dir/$f" ] && cp -a "$cef_dir/$f" "$out/"
done
rm -rf "$out/locales"
cp -a "$cef_dir/locales" "$out/locales"
# (CREDITS.html: Chromium's and its third-party licences, which travel with libcef.)
# libcef.so ships with its debug symbols (1.4 GB); the game needs none of them.
strip --strip-debug "$out/libcef.so"
chmod 755 "$out/libcef.so"
echo "Installed into $out ($(du -sh "$out" | cut -f1)). The world's screens use it the next time the game starts."
