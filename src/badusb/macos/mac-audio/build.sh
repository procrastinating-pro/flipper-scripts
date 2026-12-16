#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z mac_audio.sh (patrz ../sh-payload.sh).
set -eu
cd "$(dirname "$0")"
. ../sh-payload.sh
sh_payload mac_audio.sh ../../../../badusb/macos/reset-dzwieku-mac.txt \
  "Reset dzwieku macOS" ""
