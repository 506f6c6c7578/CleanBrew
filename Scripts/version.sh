#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/../ReleaseNotes/en"
printf '%s\n' *.md | sed -nE 's/^([0-9]+\.[0-9]+\.[0-9]+)\.md$/\1/p' | sort -V | tail -1
