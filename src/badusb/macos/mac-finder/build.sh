#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z mac_finder.sh (patrz ../sh-payload.sh).
set -eu
cd "$(dirname "$0")"
. ../sh-payload.sh
sh_payload mac_finder.sh ../../../../badusb/macos/restart-findera-mac.txt \
  "Restart Findera i Docka macOS" ""
