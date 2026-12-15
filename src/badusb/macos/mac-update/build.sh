#!/bin/bash
# Generuje badusb/macos/aktualizacja-mac.txt z mac_update.sh.
# Skrypt jest wpisywany linia po linii jako heredoc do ~/mac_update.sh
# i uruchamiany (sam usuwa swoj plik).
set -eu
cd "$(dirname "$0")"
src=mac_update.sh
out=../../../../badusb/macos/aktualizacja-mac.txt

bash -n "$src"
# Komentarze i puste linie sa pomijane (krocej wpisywac, bez '#!').
# W interaktywnym zsh/bash '!' wywoluje rozwijanie historii, a TAB dopelnianie.
if grep -vE '^[[:space:]]*(#|$)' "$src" | grep -nP '\t|!'; then
  echo "BLAD: $src nie moze zawierac TAB ani '!' (patrz linie wyzej)" >&2
  exit 1
fi

{
  echo "REM Aktualizacja systemu macOS - Flipper Zero BadUSB"
  echo "REM Wygenerowano z mac_update.sh ($(date +%F))"
  echo "REM Uklad klawiatury na Macu: ABC / U.S. / Polski Pro"
  echo "DELAY 1000"
  echo "GUI SPACE"
  echo "DELAY 700"
  echo "STRING Terminal"
  echo "DELAY 500"
  echo "ENTER"
  echo "DELAY 2000"
  echo "STRING cat > ~/mac_update.sh <<'FLIPPER_EOF'"
  echo "ENTER"
  while IFS= read -r line || [ -n "$line" ]; do
    trimmed="${line#"${line%%[! ]*}"}"
    case "$trimmed" in ''|'#'*) continue ;; esac
    echo "STRING $line"
    echo "ENTER"
  done < "$src"
  echo "STRING FLIPPER_EOF"
  echo "ENTER"
  echo "DELAY 300"
  echo "STRING clear; /bin/bash ~/mac_update.sh"
  echo "ENTER"
} > "$out"
echo "Zapisano $out"
