#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z mac_repair.sh (patrz ../sh-payload.sh).
set -eu
cd "$(dirname "$0")"
. ../sh-payload.sh
sh_payload mac_repair.sh ../../../../badusb/macos/naprawa-mac.txt \
  "Naprawa systemu macOS" ""
