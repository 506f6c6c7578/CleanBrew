#!/bin/zsh
set -euo pipefail

root="${0:A:h:h}"
layout="$root/Scripts/disk-image"
image="$root/build/CleanBrew.dmg"
contents="$(mktemp -d)"
trap 'rm -rf "$contents"' EXIT

"$root/Scripts/build-app.sh"

ditto "$root/build/CleanBrew.app" "$contents/CleanBrew.app"
ln -s /Applications "$contents/Applications"
mkdir "$contents/.background"
cp "$layout/arrow.tiff" "$contents/.background/arrow.tiff"
cp "$layout/layout" "$contents/.DS_Store"

hdiutil create -quiet -ov -volname CleanBrew -srcfolder "$contents" -fs HFS+ -format ULFO "$image"
echo "$image"
