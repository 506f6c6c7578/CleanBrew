#!/bin/zsh
set -euo pipefail

root="${0:A:h:h}"
info="$root/Nucleus/Resources/Info.plist"
tools="$root/.build/artifacts/sparkle/Sparkle/bin"
staging="$root/build/release"
previous_identifier="com.pollux.CleanBrew"
version="$("$root/Scripts/version.sh")"
notes="$root/ReleaseNotes/$version.md"

fail() {
    echo "$1" >&2
    exit 1
}

[[ -n "${CODESIGN_IDENTITY:-}" && "$CODESIGN_IDENTITY" != "-" ]] || fail "Définissez CODESIGN_IDENTITY avec votre certificat."
[[ -s "$notes" ]] || fail "Écrivez les nouveautés dans $notes"
[[ -z "$(git -C "$root" status --porcelain)" ]] ||
    fail "Validez vos modifications avec git avant de publier."

[[ "$(plutil -extract SUFeedURL raw "$info")" =~ '^https://github\.com/([^/]+/[^/]+)/releases/latest/download/appcast\.xml$' ]] ||
    fail "SUFeedURL doit pointer vers le fichier appcast.xml d'un dépôt GitHub."
repository="${match[1]}"
[[ "$(gh repo view "$repository" --json visibility --jq .visibility)" == "PUBLIC" ]] ||
    fail "Le dépôt $repository doit exister et être public."
if gh release view "v$version" --repo "$repository" >/dev/null 2>&1; then fail "La version $version est déjà publiée."; fi

swift package --package-path "$root" resolve
signing_key=()
if [[ -n "${SPARKLE_KEY_FILE:-}" ]]; then
    [[ -s "$SPARKLE_KEY_FILE" ]] || fail "Le fichier SPARKLE_KEY_FILE est vide ou introuvable."
    signing_key=(--ed-key-file "$SPARKLE_KEY_FILE")
else
    public_key="$(plutil -extract SUPublicEDKey raw "$info")"
    [[ -n "$public_key" && "$("$tools/generate_keys" -p)" == "$public_key" ]] ||
        fail "La clé de signature ne correspond pas à Info.plist. Lancez Scripts/setup-updates.sh."
fi

source "$root/Scripts/select-sdk.sh"
swift test --package-path "$root" || fail "Les tests échouent : rien n'a été publié."

"$root/Scripts/build-dmg.sh"
if codesign --display --verbose=2 "$root/build/Nucleus.app" 2>&1 | grep -q '^Authority=.*@'; then
    fail "Ce certificat contient une adresse e-mail, qui deviendrait publique. Lancez Scripts/create-certificate.sh."
fi

rm -rf "$staging"
mkdir -p "$staging"
mv "$root/build/Nucleus.dmg" "$staging/Nucleus-$version.dmg"
cp "$notes" "$staging/Nucleus-$version.md"
cat > "$staging/appcast.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
    <channel>
        <title>Nucleus</title>
        <sparkle:bundleIdentifier>$previous_identifier</sparkle:bundleIdentifier>
    </channel>
</rss>
XML
"$tools/generate_appcast" "${signing_key[@]}" --embed-release-notes --maximum-deltas 0 \
    --download-url-prefix "https://github.com/$repository/releases/download/v$version/" "$staging"
grep -q '<enclosure [^>]*sparkle:edSignature=' "$staging/appcast.xml" ||
    fail "La mise à jour n'est pas signée : la clé ne correspond pas à SUPublicEDKey dans Info.plist."
for identifier in "$previous_identifier" "$(plutil -extract CFBundleIdentifier raw "$info")"; do
    grep -qF "<sparkle:bundleIdentifier>$identifier</sparkle:bundleIdentifier>" "$staging/appcast.xml" ||
        fail "Le flux de mises à jour n'annonce pas l'identifiant $identifier."
done

gh release create "v$version" "$staging/Nucleus-$version.dmg" "$staging/appcast.xml" \
    --repo "$repository" --target "$(git -C "$root" rev-parse HEAD)" --title "Nucleus $version" --notes-file "$notes"

echo "Version $version publiée."
