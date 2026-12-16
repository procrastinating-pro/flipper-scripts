#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z linux_cups.sh (patrz ../sh-payload.sh).
set -eu
cd "$(dirname "$0")"
. ../sh-payload.sh
sh_payload linux_cups.sh ../../../../badusb/linux/reset-drukarki-linux.txt \
  "Reset kolejki drukarki Linux" ""
