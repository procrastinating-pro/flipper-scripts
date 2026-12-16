#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z linux_swcenter.sh (patrz ../sh-payload.sh).
set -eu
cd "$(dirname "$0")"
. ../sh-payload.sh
sh_payload linux_swcenter.sh ../../../../badusb/linux/naprawa-centrum-oprogramowania-linux.txt \
  "Naprawa centrum oprogramowania Linux" ""
