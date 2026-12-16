#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z mac_appstore.sh (patrz ../sh-payload.sh).
set -eu
cd "$(dirname "$0")"
. ../sh-payload.sh
sh_payload mac_appstore.sh ../../../../badusb/macos/naprawa-app-store-mac.txt \
  "Naprawa App Store macOS" ""
