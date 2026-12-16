#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z linux_reporeset.sh (patrz ../sh-payload.sh).
set -eu
cd "$(dirname "$0")"
. ../sh-payload.sh
sh_payload linux_reporeset.sh ../../../../badusb/linux/naprawa-repozytoriow-linux.txt \
  "Naprawa repozytoriow Linux" ""
