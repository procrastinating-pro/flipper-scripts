#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z win_hwtest.ps1 (patrz ../ps-payload.sh).
#
# Uzycie: ./build.sh [opcje dla win_hwtest.ps1, domyslnie: -Interactive]
#   np.   ./build.sh -Interactive -Full    -> pelny test interaktywny
#         ./build.sh -Interactive -Admin   -> od razu jako administrator (UAC)
set -eu
cd "$(dirname "$0")"
. ../ps-payload.sh
ps_payload win_hwtest.ps1 ../../../../badusb/windows/diagnostyka-windows.txt \
  "Diagnostyka systemu Windows i podzespolow" "${*:--Interactive}"
