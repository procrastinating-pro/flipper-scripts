#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z linux_avscan.sh (patrz ../sh-payload.sh).
set -eu
cd "$(dirname "$0")"
. ../sh-payload.sh
sh_payload linux_avscan.sh ../../../../badusb/linux/skan-av-linux.txt \
  "Skan antywirusowy Linux" ""
