#!/bin/zsh
set -euo pipefail

root="${0:A:h:h}"
resources="$root/CleanBrew/Resources"
app="$root/build/CleanBrew.app"
identity="${CODESIGN_IDENTITY:--}"
legacy_sdk="/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk"

if [[ -z "${SDKROOT:-}" && "$(xcode-select -p)" == "/Library/Developer/CommandLineTools" && -d "$legacy_sdk" ]]; then
    export SDKROOT="$legacy_sdk"
fi

swift build --package-path "$root" --configuration release --product CleanBrew
binary="$(swift build --package-path "$root" --configuration release --show-bin-path)/CleanBrew"

version="$(plutil -extract CFBundleShortVersionString raw "$resources/Info.plist")"
notes="$root/ReleaseNotes/$version.md"
sparkle="$app/Contents/Frameworks/Sparkle.framework"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Frameworks"
cp "$binary" "$app/Contents/MacOS/CleanBrew"
cp "$resources/Info.plist" "$app/Contents/Info.plist"
cp "$resources/AppIcon.icns" "$resources/askpass.sh" "$app/Contents/Resources/"
cp "$root/.build/artifacts/sparkle/Sparkle/LICENSE" "$app/Contents/Resources/Sparkle-LICENSE.txt"
cp "$root/LICENSE" "$app/Contents/Resources/LICENSE.txt"
if [[ -f "$notes" ]]; then cp "$notes" "$app/Contents/Resources/ReleaseNotes.md"; fi
ditto "${binary:h}/Sparkle.framework" "$sparkle"
for item in XPCServices Headers PrivateHeaders Modules; do rm -rf "$sparkle/$item" "$sparkle/Versions/B/$item"; done
install_name_tool -add_rpath "@executable_path/../Frameworks" "$app/Contents/MacOS/CleanBrew"

signature=(--force --options runtime --sign "$identity")
for item in "$sparkle/Versions/B/Autoupdate" "$sparkle/Versions/B/Updater.app" "$sparkle"; do
    codesign "${signature[@]}" "$item"
done
codesign "${signature[@]}" --entitlements "$resources/CleanBrew.entitlements" "$app"
codesign --verify --strict --deep "$app"
echo "$app"
