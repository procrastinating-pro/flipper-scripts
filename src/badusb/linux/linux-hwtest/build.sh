#!/bin/bash
# Generuje skrypt BadUSB dla Flipper Zero z linux_hwtest.sh.
# Skrypt jest kompresowany (gzip) i kodowany base64 - Flipper wpisuje ok. 2x mniej
# znakow, bez problemow ze znakami specjalnymi, a suma SHA-256 wykrywa przeklamania.
# Dane sa wpisywane na standardowe wejscie base64 i konczone Ctrl+D (bez heredoc),
# a sprawdzenie i uruchomienie idzie przez bash -c - dziala w bash, zsh i fish.
#
# Uzycie: ./build.sh [opcje dla linux_hwtest.sh, domyslnie: -i]
#   np.   ./build.sh -i -f      -> pelny test interaktywny
set -eu
cd "$(dirname "$0")"
SRC=linux_hwtest.sh
OUT=../../../../badusb/linux/diagnostyka-linux.txt
ARGS="${*:--i}"

bash -n "$SRC"
SHA=$(sha256sum "$SRC" | awk '{print $1}')
B64=$(gzip -9 -n -c "$SRC" | base64 -w 64)

{
  echo "REM Diagnostyka systemu Linux i podzespolow - Flipper Zero BadUSB"
  echo "REM Wygenerowano z $SRC ($(date +%Y-%m-%d)), opcje: $ARGS"
  echo "REM Wymaga: skrot Ctrl+Alt+T otwierajacy terminal, uklad klawiatury US / Polski (programisty)"
  echo "DELAY 1000"
  echo "CTRL-ALT t"
  echo "DELAY 2000"
  echo "REM Dekodowanie skryptu do ~/linux_hwtest.sh (koniec danych: Ctrl+D)"
  echo "STRING base64 -d | gunzip > ~/linux_hwtest.sh"
  echo "ENTER"
  echo "DELAY 300"
  printf '%s\n' "$B64" | while IFS= read -r line; do
    echo "STRING $line"
    echo "ENTER"
  done
  echo "CTRL d"
  echo "DELAY 500"
  echo "REM Weryfikacja sumy kontrolnej i uruchomienie"
  echo "STRING clear; bash -c 'if sha256sum ~/linux_hwtest.sh | grep -q $SHA; then bash ~/linux_hwtest.sh $ARGS; else echo \"BLAD: plik uszkodzony przy wpisywaniu - uruchom ponownie\"; fi'"
  echo "ENTER"
} > "$OUT"

echo "Zapisano badusb/linux/$(basename "$OUT") ($(wc -l < "$OUT") linii, $(printf '%s' "$B64" | wc -c) znakow base64, sha256 ${SHA:0:12}...)"
