#!/bin/bash
# Generuje badusb/macos/sprzatanie-mac.txt z mac_cleanup.sh.
# Skrypt jest wpisywany linia po linii jako heredoc do ~/mac_cleanup.sh
# i uruchamiany (sam usuwa swoj plik).
set -eu
cd "$(dirname "$0")"
src=mac_cleanup.sh
out=../../../../badusb/macos/sprzatanie-mac.txt

bash -n "$src"
# Komentarze i puste linie sa pomijane (krocej wpisywac, bez '#!').
# W interaktywnym zsh/bash '!' wywoluje rozwijanie historii, a TAB dopelnianie.
if grep -vE '^[[:space:]]*(#|$)' "$src" | grep -nP '\t|!'; then
  echo "BLAD: $src nie moze zawierac TAB ani '!' (patrz linie wyzej)" >&2
  exit 1
fi

{
  echo "REM Sprzatanie systemu macOS - Flipper Zero BadUSB"
  echo "REM Wygenerowano z mac_cleanup.sh ($(date +%F))"
  echo "REM Uklad klawiatury na Macu: ABC / U.S. / Polski Pro"
  echo "DELAY 1000"
  echo "GUI SPACE"
  echo "DELAY 700"
  echo "STRING Terminal"
  echo "DELAY 500"
  echo "ENTER"
  echo "DELAY 2000"
  echo "STRING cat > ~/mac_cleanup.sh <<'FLIPPER_EOF'"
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
  echo "STRING clear; /bin/bash ~/mac_cleanup.sh"
  echo "ENTER"
} > "$out"
echo "Zapisano $out"
