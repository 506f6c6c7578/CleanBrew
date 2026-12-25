#!/bin/zsh
set -euo pipefail

identifier="com.pollux.CleanBrew"
library="$HOME/Library"
trash="$HOME/.Trash/CleanBrew $(date +%Y-%m-%d-%H%M%S)"
items=(
    "/Applications/CleanBrew.app"
    "$library/Application Support/CleanBrew"
    "$library/Caches/$identifier"
    "$library/HTTPStorages/$identifier"
    "$library/Saved Application State/$identifier.savedState"
)

if pgrep -x CleanBrew >/dev/null; then
    echo "Quittez CleanBrew, puis relancez la désinstallation." >&2
    exit 1
fi

mkdir "$trash"
for item in "${items[@]}"; do
    if [[ -e "$item" ]]; then mv -n "$item" "$trash/"; fi
done
defaults delete "$identifier" 2>/dev/null || true
tccutil reset All "$identifier" >/dev/null 2>&1 || true
echo "CleanBrew est dans la Corbeille : $trash"
