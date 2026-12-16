#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z win_repair.ps1 (patrz ../ps-payload.sh).
set -eu
cd "$(dirname "$0")"
. ../ps-payload.sh
ps_payload win_repair.ps1 ../../../../badusb/windows/naprawa-windows.txt \
  "Naprawa systemu Windows" ""
