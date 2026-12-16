#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z win_netreset.ps1 (patrz ../ps-payload.sh).
set -eu
cd "$(dirname "$0")"
. ../ps-payload.sh
ps_payload win_netreset.ps1 ../../../../badusb/windows/reset-sieci-windows.txt \
  "Reset sieci Windows" ""
