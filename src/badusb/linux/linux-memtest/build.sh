#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z linux_memtest.sh (patrz ../sh-payload.sh).
set -eu
cd "$(dirname "$0")"
. ../sh-payload.sh
sh_payload linux_memtest.sh ../../../../badusb/linux/test-ramu-linux.txt \
  "Test pamieci RAM Linux" ""
