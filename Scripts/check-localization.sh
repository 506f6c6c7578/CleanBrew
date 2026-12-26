#!/bin/zsh
set -euo pipefail

root="${0:A:h:h}"
resources="$root/Nucleus/Resources"
workspace="$(mktemp -d)"
trap 'rm -rf "$workspace"' EXIT

source "$root/Scripts/select-sdk.sh"
mkdir "$workspace/strings"
swift build --package-path "$root" --scratch-path "$workspace/build" --quiet \
    -Xswiftc -emit-localized-strings -Xswiftc -emit-localized-strings-path -Xswiftc "$workspace/strings"

specifiers='"%([0-9]+[$])?(lld|[@ud])"'
keys() { plutil -convert json -o - "$1" | jq -r 'keys[] | @json'; }

jq -r ".tables.Localizable[]?.key | select(gsub($specifiers; \"\") | test(\"\\\\p{L}\")) | @json" \
    "$workspace/strings/"*.stringsdata | sort -u > "$workspace/used"
for language in en fr; do
    { keys "$resources/en.lproj/Localizable.strings"; keys "$resources/$language.lproj/Localizable.stringsdict"; } |
        sort > "$workspace/$language"
    if ! diff "$workspace/used" "$workspace/$language" > "$workspace/differences"; then
        echo "Texts to add (<) or remove (>) in $language.lproj:" >&2
        grep '^[<>]' "$workspace/differences" >&2
        exit 1
    fi
done

mismatches="$(plutil -convert json -o - "$resources/en.lproj/Localizable.strings" |
    jq -r "def specifiers: [match($specifiers; \"g\").string] | sort;
        to_entries[] | select((.key | specifiers) != (.value | specifiers)) | .key | @json")"
[[ -z "$mismatches" ]] || { echo "Texts whose variables differ:\n$mismatches" >&2; exit 1; }
echo "$(wc -l < "$workspace/used" | tr -d ' ') texts translated"
