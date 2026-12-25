#!/bin/zsh
set -euo pipefail

root="${0:A:h:h}"
info="$root/CleanBrew/Resources/Info.plist"
generate_keys="$root/.build/artifacts/sparkle/Sparkle/bin/generate_keys"

swift package --package-path "$root" resolve
"$generate_keys" >/dev/null
/usr/libexec/PlistBuddy -c "Set :SUPublicEDKey $("$generate_keys" -p)" "$info"

echo "Clé publique enregistrée dans $info"
echo "Sauvegardez la clé privée dans votre gestionnaire de mots de passe, puis supprimez le fichier exporté :"
echo "  $generate_keys -x ~/Desktop/cleanbrew-cle-privee.txt"
