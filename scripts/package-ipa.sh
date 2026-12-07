#!/bin/sh
# Wraps an unsigned .app as Payload/<App>.app inside a zip named .ipa, the layout SideStore and AltStore install.
# Usage: scripts/package-ipa.sh path/to/MarrowStation.app path/to/MarrowStation-unsigned.ipa
set -eu

app="$1"
out="$2"
[ -d "$app" ] || { echo "error: $app is not an app bundle" >&2; exit 1; }

# Verify the processed plist in the exact app going into the CI artifact.
python3 - "$app/Info.plist" <<'PYTHON'
import plistlib
import sys

with open(sys.argv[1], 'rb') as plist:
    orientations = plistlib.load(plist).get('UISupportedInterfaceOrientations')
expected = ['UIInterfaceOrientationLandscapeLeft', 'UIInterfaceOrientationLandscapeRight']
if not isinstance(orientations, list) or sorted(orientations) != expected:
    sys.exit(f"Invalid UISupportedInterfaceOrientations in {sys.argv[1]}: {orientations!r}")
PYTHON

out_dir="$(cd "$(dirname "$out")" && pwd)"
out_abs="$out_dir/$(basename "$out")"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

mkdir -p "$work/Payload"
cp -R "$app" "$work/Payload/"
rm -f "$out_abs"
(cd "$work" && zip -qry "$out_abs" Payload)
echo "Packaged $(basename "$app") into $out_abs ($(du -h "$out_abs" | cut -f1))"
