#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z win_cleanup.ps1 (patrz ../ps-payload.sh).
set -eu
cd "$(dirname "$0")"
. ../ps-payload.sh
ps_payload win_cleanup.ps1 ../../../../badusb/windows/sprzatanie-windows.txt \
  "Sprzatanie systemu Windows" ""
