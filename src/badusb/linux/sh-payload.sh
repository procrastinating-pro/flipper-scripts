#!/bin/bash
# Wspolny generator plikow BadUSB dla dluzszych skryptow Linuxa.
# Uzywany przez build.sh w podfolderach:  . ../sh-payload.sh
#   sh_payload ZRODLO.sh WYJSCIE.txt "Tytul" "argumenty skryptu"
#
# Flipper otwiera terminal (Ctrl+Alt+T), wpisuje skrypt skompresowany gzip
# i zakodowany base64 na standardowe wejscie base64 (koniec: Ctrl+D, bez
# heredoc - dziala w bash, zsh i fish), sprawdza sume SHA-256 i dopiero wtedy
# uruchamia skrypt; po zakonczeniu plik jest usuwany.

sh_payload() {
  local src=$1 out=$2 title=$3 args=$4 name sha b64
  name=$(basename "$src")
  bash -n "$src" || return 1
  sha=$(sha256sum "$src" | awk '{print $1}')
  b64=$(gzip -9 -n -c "$src" | base64 -w 64)
  {
    echo "REM $title - Flipper Zero BadUSB"
    echo "REM Wygenerowano z $name ($(date +%F))${args:+, opcje: $args}"
    echo "REM Wymaga: skrot Ctrl+Alt+T otwierajacy terminal, uklad klawiatury US / Polski (programisty)"
    echo "DELAY 1000"
    echo "CTRL-ALT t"
    echo "DELAY 2000"
    echo "REM Dekodowanie skryptu do ~/$name (koniec danych: Ctrl+D)"
    echo "STRING base64 -d | gunzip > ~/$name"
    echo "ENTER"
    echo "DELAY 300"
    printf '%s\n' "$b64" | while IFS= read -r line; do
      echo "STRING $line"
      echo "ENTER"
    done
    echo "CTRL d"
    echo "DELAY 500"
    echo "REM Weryfikacja sumy kontrolnej, uruchomienie i usuniecie pliku"
    echo "STRING clear; bash -c 'if sha256sum ~/$name | grep -q $sha; then bash ~/$name${args:+ $args}; else echo \"BLAD: plik uszkodzony przy wpisywaniu - uruchom ponownie\"; fi; rm -f ~/$name'"
    echo "ENTER"
  } > "$out"
  echo "Zapisano $out ($(wc -l < "$out") linii, $(printf '%s' "$b64" | wc -c) znakow base64, sha256 ${sha:0:12}...)"
}
