#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z linux_reports.sh (patrz ../sh-payload.sh).
set -eu
cd "$(dirname "$0")"
. ../sh-payload.sh
sh_payload linux_reports.sh ../../../../badusb/linux/raporty-linux.txt \
  "Raporty Linux do pliku" ""
