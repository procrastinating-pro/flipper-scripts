#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z win_storefix.ps1 (patrz ../ps-payload.sh).
set -eu
cd "$(dirname "$0")"
. ../ps-payload.sh
ps_payload win_storefix.ps1 ../../../../badusb/windows/naprawa-sklepu-windows.txt \
  "Naprawa Sklepu Microsoft" ""
