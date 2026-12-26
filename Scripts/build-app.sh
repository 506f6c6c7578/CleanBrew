#!/bin/zsh
set -euo pipefail

root="${0:A:h:h}"
resources="$root/Nucleus/Resources"
app="$root/build/Nucleus.app"
identity="${CODESIGN_IDENTITY:--}"
legacy_sdk="/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk"

if [[ -z "${SDKROOT:-}" && "$(xcode-select -p)" == "/Library/Developer/CommandLineTools" && -d "$legacy_sdk" ]]; then
    export SDKROOT="$legacy_sdk"
fi

swift build --package-path "$root" --configuration release --product Nucleus
binary="$(swift build --package-path "$root" --configuration release --show-bin-path)/Nucleus"

version="$("$root/Scripts/version.sh")"
notes="$root/ReleaseNotes/$version.md"
sparkle="$app/Contents/Frameworks/Sparkle.framework"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Frameworks"
cp "$binary" "$app/Contents/MacOS/Nucleus"
cp "$resources/Info.plist" "$app/Contents/Info.plist"
for key in CFBundleShortVersionString CFBundleVersion; do
    plutil -replace "$key" -string "$version" "$app/Contents/Info.plist"
done
cp "$resources/AppIcon.icns" "$resources/askpass.sh" "$app/Contents/Resources/"
cp "$root/.build/artifacts/sparkle/Sparkle/LICENSE" "$app/Contents/Resources/Sparkle-LICENSE.txt"
cp "$root/LICENSE" "$app/Contents/Resources/LICENSE.txt"
cp "$notes" "$app/Contents/Resources/ReleaseNotes.md"
ditto "${binary:h}/Sparkle.framework" "$sparkle"
for item in XPCServices Headers PrivateHeaders Modules; do rm -rf "$sparkle/$item" "$sparkle/Versions/B/$item"; done
install_name_tool -add_rpath "@executable_path/../Frameworks" "$app/Contents/MacOS/Nucleus"
minimum="$(plutil -extract LSMinimumSystemVersion raw "$app/Contents/Info.plist")"
vtool -set-build-version macos "$minimum" "$(xcrun --show-sdk-version)" -replace \
    -output "$app/Contents/MacOS/Nucleus" "$app/Contents/MacOS/Nucleus"

signature=(--force --options runtime --sign "$identity")
for item in "$sparkle/Versions/B/Autoupdate" "$sparkle/Versions/B/Updater.app" "$sparkle"; do
    codesign "${signature[@]}" "$item"
done
codesign "${signature[@]}" --entitlements "$resources/Nucleus.entitlements" "$app"
codesign --verify --strict --deep "$app"
echo "$app"
