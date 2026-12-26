legacy_sdk="/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk"

if [[ -z "${SDKROOT:-}" && "$(xcode-select -p)" == "/Library/Developer/CommandLineTools" && -d "$legacy_sdk" ]]; then
    export SDKROOT="$legacy_sdk"
fi
