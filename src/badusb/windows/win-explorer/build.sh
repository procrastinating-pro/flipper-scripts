#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z win_explorer.ps1 (patrz ../ps-payload.sh).
set -eu
cd "$(dirname "$0")"
. ../ps-payload.sh
ps_payload win_explorer.ps1 ../../../../badusb/windows/restart-eksploratora-windows.txt \
  "Restart Eksploratora Windows" ""
