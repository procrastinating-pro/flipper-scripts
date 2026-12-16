#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z mac_snapshot.sh (patrz ../sh-payload.sh).
set -eu
cd "$(dirname "$0")"
. ../sh-payload.sh
sh_payload mac_snapshot.sh ../../../../badusb/macos/migawka-mac.txt \
  "Migawka systemu macOS" ""
