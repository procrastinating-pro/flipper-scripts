#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z win_wureset.ps1 (patrz ../ps-payload.sh).
set -eu
cd "$(dirname "$0")"
. ../ps-payload.sh
ps_payload win_wureset.ps1 ../../../../badusb/windows/reset-wu-windows.txt \
  "Reset Windows Update" ""
