#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z mac_hwtest.sh.
# Skrypt jest kompresowany (gzip) i kodowany base64 - Flipper wpisuje ok. 2x mniej
# znakow, bez problemow ze znakami specjalnymi, a suma SHA-256 wykrywa przeklamania.
#
# Uzycie: ./build.sh [opcje dla mac_hwtest.sh, domyslnie: -i]
#   np.   ./build.sh -i -f      -> pelny test interaktywny
set -eu
cd "$(dirname "$0")"
SRC=mac_hwtest.sh
OUT=../../../../badusb/macos/diagnostyka-mac.txt
ARGS="${*:--i}"

SHA=$(sha256sum "$SRC" | awk '{print $1}')
B64=$(gzip -9 -n -c "$SRC" | base64 -w 64)

{
  echo "REM Test podzespolow macOS - Flipper Zero BadUSB"
  echo "REM Wygenerowano z $SRC ($(date +%Y-%m-%d)), opcje: $ARGS"
  echo "REM Uklad klawiatury na Macu: ABC / U.S. / Polski Pro"
  echo "DELAY 1000"
  echo "GUI SPACE"
  echo "DELAY 700"
  echo "STRING Terminal"
  echo "DELAY 500"
  echo "ENTER"
  echo "DELAY 2000"
  echo "REM Dekodowanie skryptu do ~/mac_hwtest.sh"
  echo "STRING base64 -D <<'B64' | gunzip > ~/mac_hwtest.sh"
  echo "ENTER"
  echo "DELAY 300"
  printf '%s\n' "$B64" | while IFS= read -r line; do
    echo "STRING $line"
    echo "ENTER"
  done
  echo "STRING B64"
  echo "ENTER"
  echo "DELAY 500"
  echo "REM Weryfikacja sumy kontrolnej i uruchomienie"
  echo "STRING clear; if shasum -a 256 ~/mac_hwtest.sh | grep -q $SHA; then chmod +x ~/mac_hwtest.sh && /bin/bash ~/mac_hwtest.sh $ARGS; else echo 'BLAD: plik uszkodzony przy wpisywaniu - uruchom ponownie'; fi"
  echo "ENTER"
} > "$OUT"

echo "Zapisano badusb/macos/$(basename "$OUT") ($(wc -l < "$OUT") linii, $(printf '%s' "$B64" | wc -c) znakow base64, sha256 ${SHA:0:12}...)"
