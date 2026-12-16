#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z linux_audio.sh (patrz ../sh-payload.sh).
set -eu
cd "$(dirname "$0")"
. ../sh-payload.sh
sh_payload linux_audio.sh ../../../../badusb/linux/reset-dzwieku-linux.txt \
  "Reset dzwieku Linux" ""
