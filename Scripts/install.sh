#!/bin/zsh
set -euo pipefail

root="${0:A:h:h}"
destination="/Applications/CleanBrew.app"

if pgrep -x CleanBrew >/dev/null; then
    echo "Quittez CleanBrew, puis relancez l'installation." >&2
    exit 1
fi

"$root/Scripts/build-app.sh"
rm -rf "$destination"
ditto "$root/build/CleanBrew.app" "$destination"
codesign --verify --strict "$destination"
echo "Installée : $destination"
