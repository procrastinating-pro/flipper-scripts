#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z win_update.ps1 (patrz ../ps-payload.sh).
set -eu
cd "$(dirname "$0")"
. ../ps-payload.sh
ps_payload win_update.ps1 ../../../../badusb/windows/aktualizacja-windows.txt \
  "Aktualizacja systemu Windows" ""
