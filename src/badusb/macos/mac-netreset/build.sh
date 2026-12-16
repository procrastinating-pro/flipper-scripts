#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z mac_netreset.sh (patrz ../sh-payload.sh).
set -eu
cd "$(dirname "$0")"
. ../sh-payload.sh
sh_payload mac_netreset.sh ../../../../badusb/macos/reset-sieci-mac.txt \
  "Reset sieci macOS" ""
