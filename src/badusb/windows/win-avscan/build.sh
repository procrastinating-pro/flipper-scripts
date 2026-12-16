#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z win_avscan.ps1 (patrz ../ps-payload.sh).
set -eu
cd "$(dirname "$0")"
. ../ps-payload.sh
ps_payload win_avscan.ps1 ../../../../badusb/windows/skan-av-windows.txt \
  "Skan antywirusowy Windows" ""
