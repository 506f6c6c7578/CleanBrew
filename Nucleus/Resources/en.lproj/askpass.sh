#!/bin/sh
exec /usr/bin/osascript \
    -e 'display dialog "Homebrew needs your administrator password to continue." with title "Nucleus" default answer "" with hidden answer buttons {"Cancel", "Continue"} default button "Continue" cancel button "Cancel" with icon caution' \
    -e 'text returned of result'
