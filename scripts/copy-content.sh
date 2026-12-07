#!/bin/sh
# Xcode build phase: bundle data/*.json, the single source of truth for tunables, as MarrowStation.app/Content/.
# There is no checked-in copy anywhere else, so the app's content cannot drift from data/.
set -eu

src="${SRCROOT}/data"
dst="${TARGET_BUILD_DIR}/${UNLOCALIZED_RESOURCES_FOLDER_PATH}/Content"

rm -rf "$dst"
mkdir -p "$dst"

count=0
for f in "$src"/*.json; do
  [ -e "$f" ] || continue
  cp "$f" "$dst/"
  count=$((count + 1))
done

if [ "$count" -eq 0 ]; then
  echo "error: no JSON files found in $src"
  exit 1
fi
echo "Bundled $count content files from $src into $dst"
