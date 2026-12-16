#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z win_memtest.ps1 (patrz ../ps-payload.sh).
set -eu
cd "$(dirname "$0")"
. ../ps-payload.sh
ps_payload win_memtest.ps1 ../../../../badusb/windows/test-ramu-windows.txt \
  "Test pamieci RAM Windows" ""
