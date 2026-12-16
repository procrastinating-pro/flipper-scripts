#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z linux_netreset.sh (patrz ../sh-payload.sh).
set -eu
cd "$(dirname "$0")"
. ../sh-payload.sh
sh_payload linux_netreset.sh ../../../../badusb/linux/reset-sieci-linux.txt \
  "Reset sieci Linux" ""
