#!/bin/zsh
set -euo pipefail

identifiers=("com.pollux.nucleus" "com.pollux.CleanBrew")
library="$HOME/Library"
trash="$HOME/.Trash/Nucleus $(date +%Y-%m-%d-%H%M%S)"
items=(
    "/Applications/Nucleus.app"
    "/Applications/CleanBrew.app"
    "$library/Application Support/CleanBrew"
)
for identifier in "${identifiers[@]}"; do
    items+=(
        "$library/Caches/$identifier"
        "$library/HTTPStorages/$identifier"
        "$library/Saved Application State/$identifier.savedState"
        "$library/Containers/$identifier.finder"
    )
done

if pgrep -x Nucleus >/dev/null; then
    echo "Quit Nucleus, then run the uninstallation again." >&2
    exit 1
fi

for link in /opt/homebrew/bin/nucleus /usr/local/bin/nucleus; do
    if [[ -L "$link" && "$(readlink "$link")" == */Nucleus.app/Contents/MacOS/nucleus-cli ]]; then
        rm "$link" 2>/dev/null || echo "Also delete this link: sudo rm $link" >&2
    fi
done
mkdir "$trash"
for item in "${items[@]}"; do
    if [[ -e "$item" ]]; then mv -n "$item" "$trash/"; fi
done
for identifier in "${identifiers[@]}"; do
    defaults delete "$identifier" 2>/dev/null || true
    tccutil reset All "$identifier" >/dev/null 2>&1 || true
done
echo "Nucleus is in the Trash: $trash"
