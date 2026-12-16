#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z linux_snapshot.sh (patrz ../sh-payload.sh).
set -eu
cd "$(dirname "$0")"
. ../sh-payload.sh
sh_payload linux_snapshot.sh ../../../../badusb/linux/migawka-linux.txt \
  "Migawka systemu Linux" ""
