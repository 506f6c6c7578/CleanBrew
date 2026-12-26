#!/bin/zsh
set -euo pipefail

root="${0:A:h:h}"
destination="/Applications/Nucleus.app"

if pgrep -x Nucleus >/dev/null; then
    echo "Quit Nucleus, then run the installation again." >&2
    exit 1
fi

"$root/Scripts/build-app.sh"
rm -rf "$destination"
ditto "$root/build/Nucleus.app" "$destination"
codesign --verify --strict "$destination"
echo "Installed: $destination"
