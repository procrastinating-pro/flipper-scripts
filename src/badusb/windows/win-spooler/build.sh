#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z win_spooler.ps1 (patrz ../ps-payload.sh).
set -eu
cd "$(dirname "$0")"
. ../ps-payload.sh
ps_payload win_spooler.ps1 ../../../../badusb/windows/reset-drukarki-windows.txt \
  "Reset kolejki drukarki Windows" ""
