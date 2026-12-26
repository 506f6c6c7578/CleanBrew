#!/bin/zsh
set -euo pipefail

root="${0:A:h:h}"
info="$root/Nucleus/Resources/Info.plist"
generate_keys="$root/.build/artifacts/sparkle/Sparkle/bin/generate_keys"

swift package --package-path "$root" resolve
"$generate_keys" >/dev/null
/usr/libexec/PlistBuddy -c "Set :SUPublicEDKey $("$generate_keys" -p)" "$info"

echo "Public key saved in $info"
echo "Save the private key in your password manager, then delete the exported file:"
echo "  $generate_keys -x ~/Desktop/nucleus-private-key.txt"
