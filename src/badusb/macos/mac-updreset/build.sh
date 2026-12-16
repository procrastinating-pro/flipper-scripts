#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z mac_updreset.sh (patrz ../sh-payload.sh).
set -eu
cd "$(dirname "$0")"
. ../sh-payload.sh
sh_payload mac_updreset.sh ../../../../badusb/macos/reset-aktualizacji-mac.txt \
  "Reset aktualizacji macOS" ""
