#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z win_restorepoint.ps1 (patrz ../ps-payload.sh).
set -eu
cd "$(dirname "$0")"
. ../ps-payload.sh
ps_payload win_restorepoint.ps1 ../../../../badusb/windows/punkt-przywracania-windows.txt \
  "Punkt przywracania Windows" ""
