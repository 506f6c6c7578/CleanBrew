#!/bin/zsh
set -euo pipefail

root="${0:A:h:h}"
info="$root/CleanBrew/Resources/Info.plist"
tools="$root/.build/artifacts/sparkle/Sparkle/bin"
staging="$root/build/release"
version="${1:-}"
notes="$root/ReleaseNotes/$version.md"

fail() {
    echo "$1" >&2
    exit 1
}

[[ "$version" =~ '^[0-9]+\.[0-9]+\.[0-9]+$' ]] || fail "Usage : CODESIGN_IDENTITY=\"<empreinte>\" Scripts/release.sh 1.2.0"
[[ -n "${CODESIGN_IDENTITY:-}" && "$CODESIGN_IDENTITY" != "-" ]] || fail "Définissez CODESIGN_IDENTITY avec votre certificat."
[[ -s "$notes" ]] || fail "Écrivez les nouveautés dans $notes"
[[ -z "$(git -C "$root" status --porcelain -- . ":!CleanBrew/Resources/Info.plist" ":!ReleaseNotes")" ]] ||
    fail "Validez vos modifications avec git avant de publier."

current="$(plutil -extract CFBundleShortVersionString raw "$info")"
[[ "$(printf '%s\n' "$current" "$version" | sort -V | tail -1)" == "$version" ]] ||
    fail "La version $version est antérieure à la version actuelle ($current)."

[[ "$(plutil -extract SUFeedURL raw "$info")" =~ '^https://github\.com/([^/]+/[^/]+)/releases/latest/download/appcast\.xml$' ]] ||
    fail "SUFeedURL doit pointer vers le fichier appcast.xml d'un dépôt GitHub."
repository="${match[1]}"
[[ "$(gh repo view "$repository" --json visibility --jq .visibility)" == "PUBLIC" ]] ||
    fail "Le dépôt $repository doit exister et être public."
if gh release view "v$version" --repo "$repository" >/dev/null 2>&1; then fail "La version $version est déjà publiée."; fi

swift package --package-path "$root" resolve
public_key="$(plutil -extract SUPublicEDKey raw "$info")"
[[ -n "$public_key" && "$("$tools/generate_keys" -p)" == "$public_key" ]] ||
    fail "La clé de signature ne correspond pas à Info.plist. Lancez Scripts/setup-updates.sh."

/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $version" -c "Set :CFBundleVersion $version" "$info"
"$root/Scripts/build-app.sh"
if codesign --display --verbose=2 "$root/build/CleanBrew.app" 2>&1 | grep -q '^Authority=.*@'; then
    fail "Ce certificat contient une adresse e-mail, qui deviendrait publique. Lancez Scripts/create-certificate.sh."
fi

rm -rf "$staging"
mkdir -p "$staging"
ditto -c -k --sequesterRsrc --keepParent "$root/build/CleanBrew.app" "$staging/CleanBrew-$version.zip"
cp "$notes" "$staging/CleanBrew-$version.md"
"$tools/generate_appcast" --embed-release-notes --maximum-deltas 0 \
    --download-url-prefix "https://github.com/$repository/releases/download/v$version/" "$staging"

if [[ -n "$(git -C "$root" status --porcelain -- "$info" "$notes")" ]]; then
    git -C "$root" add -- "$info" "$notes"
    git -C "$root" commit --quiet --message "chore: release $version" -- "$info" "$notes"
fi
git -C "$root" push origin HEAD

gh release create "v$version" "$staging/CleanBrew-$version.zip" "$staging/appcast.xml" \
    --repo "$repository" --target "$(git -C "$root" rev-parse HEAD)" --title "CleanBrew $version" --notes-file "$notes"

echo "Version $version publiée."
