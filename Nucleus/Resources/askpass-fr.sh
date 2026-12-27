#!/bin/sh
exec /usr/bin/osascript \
    -e 'display dialog "Homebrew a besoin de votre mot de passe administrateur pour continuer. Sans lui, une application en cours de mise à jour peut rester incomplète." with title "Nucleus" default answer "" with hidden answer buttons {"Annuler", "Continuer"} default button "Continuer" cancel button "Annuler" with icon caution' \
    -e 'text returned of result'
