#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z mac_avscan.sh (patrz ../sh-payload.sh).
set -eu
cd "$(dirname "$0")"
. ../sh-payload.sh
sh_payload mac_avscan.sh ../../../../badusb/macos/skan-av-mac.txt \
  "Skan antywirusowy macOS" ""
