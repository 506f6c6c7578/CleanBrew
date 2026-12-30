#!/bin/zsh
set -euo pipefail

root="${0:A:h:h}"
version="26.07"
checksum="c3278c141c50d4dbd3a6e884a88ef25802f1b64bdbdd49ee1525c180c58cf400"
folder="$root/.build/7zip"
archive="$folder/7z-$version.tar.xz"

mkdir -p "$folder"
if ! shasum -a 256 --check --status <<< "$checksum  $archive" 2>/dev/null; then
    curl --fail --silent --show-error --location --proto '=https' --max-time 120 --output "$archive" \
        "https://github.com/ip7z/7zip/releases/download/$version/7z${version/./}-mac.tar.xz"
    if ! shasum -a 256 --check --status <<< "$checksum  $archive"; then
        rm -f "$archive"
        echo "The 7-Zip archive does not match its expected checksum" >&2
        exit 1
    fi
fi
tar -xf "$archive" -C "$folder" 7zz License.txt
echo "$folder"
