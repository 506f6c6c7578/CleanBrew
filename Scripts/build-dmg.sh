#!/bin/zsh
set -euo pipefail

root="${0:A:h:h}"
layout="$root/Scripts/disk-image"
image="$root/build/Nucleus.dmg"
contents="$(mktemp -d)"
trap 'rm -rf "$contents"' EXIT

"$root/Scripts/build-app.sh"

ditto "$root/build/Nucleus.app" "$contents/Nucleus.app"
ln -s /Applications "$contents/Applications"
mkdir "$contents/.background"
cp "$layout/arrow.tiff" "$contents/.background/arrow.tiff"
cp "$layout/layout" "$contents/.DS_Store"

hdiutil create -quiet -ov -volname Nucleus -srcfolder "$contents" -fs HFS+ -format ULFO "$image"
echo "$image"
