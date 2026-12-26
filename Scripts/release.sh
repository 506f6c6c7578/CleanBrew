#!/bin/zsh
set -euo pipefail

root="${0:A:h:h}"
info="$root/Nucleus/Resources/Info.plist"
version="${1:-}"
notes="$root/ReleaseNotes/$version.md"
branch="release/$version"

fail() {
    echo "$1" >&2
    exit 1
}

[[ "$version" =~ '^[0-9]+\.[0-9]+\.[0-9]+$' ]] || fail "Usage : Scripts/release.sh 1.3.0"
[[ -s "$notes" ]] || fail "Écrivez les nouveautés dans $notes"

cd "$root"
[[ -z "$(git status --porcelain -- . ":!ReleaseNotes/$version.md")" ]] || fail "Validez vos modifications avec git avant de publier."

current="$(plutil -extract CFBundleShortVersionString raw "$info")"
[[ "$version" != "$current" && "$(printf '%s\n' "$current" "$version" | sort -V | tail -1)" == "$version" ]] ||
    fail "La version $version doit être supérieure à la version actuelle ($current)."

git switch --create "$branch"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $version" -c "Set :CFBundleVersion $version" "$info"
git add -- "$info" "$notes"
git commit --quiet --message "chore: release $version"
git push --set-upstream origin "$branch"
gh pr create --base main --head "$branch" --title "chore: release $version" --body-file "$notes"

echo "Fusionnez cette pull request pour publier la version $version."
