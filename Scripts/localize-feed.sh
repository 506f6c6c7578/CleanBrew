#!/bin/zsh
set -euo pipefail

feed="$1"
version="$2"
notes="${0:A:h:h}/ReleaseNotes"
descriptions="$(mktemp)"
trap 'rm -f "$descriptions"' EXIT

for language in en fr; do
    printf '            <description xml:lang="%s" sparkle:format="markdown"><![CDATA[%s]]></description>\n' \
        "$language" "$(cat "$notes/$language/$version.md")"
done > "$descriptions"
sed -i '' "/<sparkle:minimumSystemVersion>/r $descriptions" "$feed"
[[ "$(grep -c '<description xml:lang=' "$feed")" == 2 ]]
