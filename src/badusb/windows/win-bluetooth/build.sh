#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z win_bluetooth.ps1 (patrz ../ps-payload.sh).
set -eu
cd "$(dirname "$0")"
. ../ps-payload.sh
ps_payload win_bluetooth.ps1 ../../../../badusb/windows/reset-bluetooth-windows.txt \
  "Reset Bluetooth Windows" ""
