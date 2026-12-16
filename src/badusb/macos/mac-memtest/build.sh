#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z mac_memtest.sh (patrz ../sh-payload.sh).
set -eu
cd "$(dirname "$0")"
. ../sh-payload.sh
sh_payload mac_memtest.sh ../../../../badusb/macos/test-ramu-mac.txt \
  "Test pamieci RAM macOS" ""
