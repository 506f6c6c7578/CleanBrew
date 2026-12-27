#!/bin/zsh
set -euo pipefail

root="${0:A:h:h}"
resources="$root/Nucleus/Resources"
app="$root/build/Nucleus.app"
identity="${CODESIGN_IDENTITY:--}"

source "$root/Scripts/select-sdk.sh"

for product in Nucleus nucleus-cli; do
    swift build --package-path "$root" --configuration release --product "$product"
done
products="$(swift build --package-path "$root" --configuration release --show-bin-path)"

version="$("$root/Scripts/version.sh")"
sparkle="$app/Contents/Frameworks/Sparkle.framework"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$app/Contents/Frameworks"
cp "$products/Nucleus" "$products/nucleus-cli" "$app/Contents/MacOS/"
cp "$resources/Info.plist" "$app/Contents/Info.plist"
for key in CFBundleShortVersionString CFBundleVersion; do
    plutil -replace "$key" -string "$version" "$app/Contents/Info.plist"
done
cp "$resources/AppIcon.icns" "$resources/"askpass-*.sh "$app/Contents/Resources/"
for language in fr en; do
    localization="$app/Contents/Resources/$language.lproj"
    ditto "$resources/$language.lproj" "$localization"
    ditto "$root/ReleaseNotes/$language" "$localization/ReleaseNotes"
done
sed -E 's/^("([^"\\]|\\.)*") = .*;$/\1 = \1;/' "$resources/en.lproj/Localizable.strings" \
    > "$app/Contents/Resources/fr.lproj/Localizable.strings"
if [[ -n "$(find "$app/Contents/Resources/"*.lproj -type f -perm +111)" ]]; then
    echo "macOS refuses to run executables stored in .lproj folders" >&2
    exit 1
fi
cp "$root/.build/artifacts/sparkle/Sparkle/LICENSE" "$app/Contents/Resources/Sparkle-LICENSE.txt"
cp "$root/LICENSE" "$app/Contents/Resources/LICENSE.txt"
ditto "$products/Sparkle.framework" "$sparkle"
for item in XPCServices Headers PrivateHeaders Modules; do rm -rf "$sparkle/$item" "$sparkle/Versions/B/$item"; done
install_name_tool -add_rpath "@executable_path/../Frameworks" "$app/Contents/MacOS/Nucleus"
minimum="$(plutil -extract LSMinimumSystemVersion raw "$app/Contents/Info.plist")"
for executable in "$app/Contents/MacOS/"*; do
    vtool -set-build-version macos "$minimum" "$(xcrun --show-sdk-version)" -replace -output "$executable" "$executable"
done

signature=(--force --options runtime --sign "$identity")
for item in "$sparkle/Versions/B/Autoupdate" "$sparkle/Versions/B/Updater.app" "$sparkle"; do
    codesign "${signature[@]}" "$item"
done
codesign "${signature[@]}" --identifier com.pollux.nucleus.cli "$app/Contents/MacOS/nucleus-cli"
codesign "${signature[@]}" --entitlements "$resources/Nucleus.entitlements" "$app"
codesign --verify --strict --deep "$app"
echo "$app"
