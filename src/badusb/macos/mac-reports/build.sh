#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z mac_reports.sh (patrz ../sh-payload.sh).
set -eu
cd "$(dirname "$0")"
. ../sh-payload.sh
sh_payload mac_reports.sh ../../../../badusb/macos/raporty-mac.txt \
  "Raporty macOS do pliku" ""
