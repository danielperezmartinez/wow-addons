#!/usr/bin/env bash
# Builds AddonUpdater.exe for Windows and its setup, from Linux (CI and local).
# Needs: rustup (rust-toolchain.toml installs the Windows target),
# x86_64-w64-mingw32-gcc + windres (gcc-mingw-w64-x86-64) and makensis (nsis).
# Writes to $OUT (default: dist/): AddonUpdater-Setup.exe and app.json, the file
# the app reads to offer its own updates.
set -euo pipefail

crate="$(cd "$(dirname "$0")/.." && pwd)"
cd "$crate"
out="$(mkdir -p "${OUT:-dist}" && cd "${OUT:-dist}" && pwd)"
target_dir="${CARGO_TARGET_DIR:-$crate/target}"

version="$(sed -n 's/^version = "\(.*\)"/\1/p' Cargo.toml | head -n1)"
[ -n "$version" ] || { echo "No version in Cargo.toml" >&2; exit 1; }

cargo build --release --locked --target x86_64-pc-windows-gnu
exe="$target_dir/x86_64-pc-windows-gnu/release/AddonUpdater.exe"
ls -l "$exe"

makensis -V2 -DVERSION="$version" -DEXE="$exe" -DOUTFILE="$out/AddonUpdater-Setup.exe" "$crate/installer/AddonUpdater.nsi"

sha="$(sha256sum "$out/AddonUpdater-Setup.exe" | cut -d' ' -f1)"
printf '{\n  "version": "%s",\n  "setup": "AddonUpdater-Setup.exe",\n  "sha256": "%s"\n}\n' "$version" "$sha" > "$out/app.json"
ls -l "$out"
cat "$out/app.json"
