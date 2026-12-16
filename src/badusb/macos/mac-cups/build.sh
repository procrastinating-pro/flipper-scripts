#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z mac_cups.sh (patrz ../sh-payload.sh).
set -eu
cd "$(dirname "$0")"
. ../sh-payload.sh
sh_payload mac_cups.sh ../../../../badusb/macos/reset-drukarki-mac.txt \
  "Reset kolejki drukarki macOS" ""
