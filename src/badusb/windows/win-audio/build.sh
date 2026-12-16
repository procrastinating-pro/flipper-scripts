#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z win_audio.ps1 (patrz ../ps-payload.sh).
set -eu
cd "$(dirname "$0")"
. ../ps-payload.sh
ps_payload win_audio.ps1 ../../../../badusb/windows/reset-dzwieku-windows.txt \
  "Reset dzwieku Windows" ""
