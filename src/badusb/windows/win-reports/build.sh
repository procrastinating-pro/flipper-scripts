#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z win_reports.ps1 (patrz ../ps-payload.sh).
set -eu
cd "$(dirname "$0")"
. ../ps-payload.sh
ps_payload win_reports.ps1 ../../../../badusb/windows/raporty-windows.txt \
  "Raporty Windows do pliku" ""
