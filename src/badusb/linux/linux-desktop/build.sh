#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z linux_desktop.sh (patrz ../sh-payload.sh).
set -eu
cd "$(dirname "$0")"
. ../sh-payload.sh
sh_payload linux_desktop.sh ../../../../badusb/linux/restart-pulpitu-linux.txt \
  "Restart pulpitu Linux" ""
