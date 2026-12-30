#!/bin/zsh
set -euo pipefail

root="${0:A:h:h}"
info="$root/Nucleus/Resources/Info.plist"
tools="$root/.build/artifacts/sparkle/Sparkle/bin"
staging="$root/build/release"
previous_identifier="com.pollux.CleanBrew"
version="$("$root/Scripts/version.sh")"
notes="$root/ReleaseNotes"
languages=(en fr)

fail() {
    echo "$1" >&2
    exit 1
}

[[ -n "${CODESIGN_IDENTITY:-}" && "$CODESIGN_IDENTITY" != "-" ]] || fail "Set CODESIGN_IDENTITY to your certificate."
for language in $languages; do
    [[ -s "$notes/$language/$version.md" ]] || fail "Write what is new in $notes/$language/$version.md"
done
[[ -z "$(git -C "$root" status --porcelain)" ]] ||
    fail "Commit your changes before publishing."

[[ "$(plutil -extract SUFeedURL raw "$info")" =~ '^https://github\.com/([^/]+/[^/]+)/releases/latest/download/appcast\.xml$' ]] ||
    fail "SUFeedURL must point to the appcast.xml file of a GitHub repository."
repository="${match[1]}"
[[ "$(gh repo view "$repository" --json visibility --jq .visibility)" == "PUBLIC" ]] ||
    fail "The repository $repository must exist and be public."
if gh release view "v$version" --repo "$repository" >/dev/null 2>&1; then fail "Version $version is already published."; fi

swift package --package-path "$root" resolve
signing_key=()
if [[ -n "${SPARKLE_KEY_FILE:-}" ]]; then
    [[ -s "$SPARKLE_KEY_FILE" ]] || fail "The SPARKLE_KEY_FILE file is empty or missing."
    signing_key=(--ed-key-file "$SPARKLE_KEY_FILE")
else
    public_key="$(plutil -extract SUPublicEDKey raw "$info")"
    [[ -n "$public_key" && "$("$tools/generate_keys" -p)" == "$public_key" ]] ||
        fail "The signing key does not match Info.plist. Run Scripts/setup-updates.sh."
fi

source "$root/Scripts/select-sdk.sh"
"$root/Scripts/check-localization.sh" || fail "Some texts are not translated: nothing was published."
"$root/Scripts/fetch-7zip.sh" >/dev/null || fail "7-Zip could not be fetched: nothing was published."
swift test --package-path "$root" || fail "The tests fail: nothing was published."

"$root/Scripts/build-dmg.sh"
if codesign --display --verbose=2 "$root/build/Nucleus.app" 2>&1 | grep -q '^Authority=.*@'; then
    fail "This certificate contains an email address, which would become public. Run Scripts/create-certificate.sh."
fi

rm -rf "$staging"
mkdir -p "$staging"
mv "$root/build/Nucleus.dmg" "$staging/Nucleus-$version.dmg"
cat > "$staging/appcast.xml" <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
    <channel>
        <title>Nucleus</title>
        <sparkle:bundleIdentifier>$previous_identifier</sparkle:bundleIdentifier>
    </channel>
</rss>
XML
"$tools/generate_appcast" "${signing_key[@]}" --maximum-deltas 0 \
    --download-url-prefix "https://github.com/$repository/releases/download/v$version/" "$staging"
grep -q '<enclosure [^>]*sparkle:edSignature=' "$staging/appcast.xml" ||
    fail "The update is not signed: the key does not match SUPublicEDKey in Info.plist."
for identifier in "$previous_identifier" "$(plutil -extract CFBundleIdentifier raw "$info")"; do
    grep -qF "<sparkle:bundleIdentifier>$identifier</sparkle:bundleIdentifier>" "$staging/appcast.xml" ||
        fail "The update feed does not announce the identifier $identifier."
done

"$root/Scripts/localize-feed.sh" "$staging/appcast.xml" "$version"
"$tools/sign_update" "${signing_key[@]}" "$staging/appcast.xml"
"$tools/sign_update" "${signing_key[@]}" --verify "$staging/appcast.xml" || fail "The update feed is not signed."

{
    cat "$notes/en/$version.md"
    printf '\n<details>\n<summary>Français</summary>\n\n'
    cat "$notes/fr/$version.md"
    printf '\n</details>\n'
} > "$staging/notes.md"
gh release create "v$version" "$staging/Nucleus-$version.dmg" "$staging/appcast.xml" \
    --repo "$repository" --target "$(git -C "$root" rev-parse HEAD)" --title "Nucleus $version" --notes-file "$staging/notes.md"

echo "Version $version published."
