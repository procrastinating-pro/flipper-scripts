#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z linux_bluetooth.sh (patrz ../sh-payload.sh).
set -eu
cd "$(dirname "$0")"
. ../sh-payload.sh
sh_payload linux_bluetooth.sh ../../../../badusb/linux/reset-bluetooth-linux.txt \
  "Reset Bluetooth Linux" ""
