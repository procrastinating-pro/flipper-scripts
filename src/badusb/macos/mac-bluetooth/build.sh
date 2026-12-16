#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z mac_bluetooth.sh (patrz ../sh-payload.sh).
set -eu
cd "$(dirname "$0")"
. ../sh-payload.sh
sh_payload mac_bluetooth.sh ../../../../badusb/macos/reset-bluetooth-mac.txt \
  "Reset Bluetooth macOS" ""
