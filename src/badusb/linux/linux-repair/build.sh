#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z linux_repair.sh (patrz ../sh-payload.sh).
set -eu
cd "$(dirname "$0")"
. ../sh-payload.sh
sh_payload linux_repair.sh ../../../../badusb/linux/naprawa-linux.txt \
  "Naprawa systemu Linux" ""
