#!/bin/sh
# Wraps an unsigned .app as Payload/<App>.app inside a zip named .ipa, the layout SideStore and AltStore install.
# Usage: scripts/package-ipa.sh path/to/MarrowStation.app path/to/MarrowStation-unsigned.ipa
set -eu

app="$1"
out="$2"
[ -d "$app" ] || { echo "error: $app is not an app bundle" >&2; exit 1; }

out_dir="$(cd "$(dirname "$out")" && pwd)"
out_abs="$out_dir/$(basename "$out")"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

mkdir -p "$work/Payload"
cp -R "$app" "$work/Payload/"
rm -f "$out_abs"
(cd "$work" && zip -qry "$out_abs" Payload)
echo "Packaged $(basename "$app") into $out_abs ($(du -h "$out_abs" | cut -f1))"
