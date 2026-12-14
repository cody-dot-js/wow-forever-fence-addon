#!/bin/sh
# Builds the release zip: dist/Fence-<version>.zip, with one top folder
# `Fence` that holds only the files the game needs. Tests, tools, and docs
# stay out (see .gitattributes). The zip comes from the last commit, not from
# the working tree.
#
# Usage: tools/package.sh
set -eu

cd "$(dirname "$0")/.."
version=$(sed -n 's/^## Version: *//p' Fence.toc | tr -d '\r')
[ -n "$version" ] || { echo "No '## Version:' line in Fence.toc" >&2; exit 1; }

zip="dist/Fence-$version.zip"
mkdir -p dist
rm -f "$zip"
git archive --format=zip --prefix=Fence/ -o "$zip" HEAD

# Validate the zip: the exact file list, and each file the .toc loads.
expected="Fence/
Fence/Core.lua
Fence/Fence.lua
Fence/Fence.toc
Fence/LICENSE
Fence/README.md"
actual=$(unzip -Z1 "$zip" | LC_ALL=C sort)
if [ "$actual" != "$(printf '%s\n' "$expected" | LC_ALL=C sort)" ]; then
  echo "Unexpected files in $zip:" >&2
  echo "$actual" >&2
  exit 1
fi
for file in $(grep -v '^##' Fence.toc | tr -d '\r' | grep -v '^$'); do
  echo "$actual" | grep -qx "Fence/$file" || { echo "$file is in Fence.toc but not in $zip" >&2; exit 1; }
done

echo "$zip ($(wc -c < "$zip" | tr -d ' ') bytes)"
