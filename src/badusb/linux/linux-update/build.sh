#!/bin/bash
# Generuje badusb/linux/aktualizacja-linux.txt z linux_update.sh.
# Skrypt jest wpisywany linia po linii jako heredoc do ~/linux_update.sh,
# uruchamiany i usuwany.
set -eu
cd "$(dirname "$0")"
src=linux_update.sh
out=../../../../badusb/linux/aktualizacja-linux.txt

bash -n "$src"
# Komentarze i puste linie sa pomijane (krocej wpisywac, bez '#!').
# W interaktywnym bashu '!' wywoluje rozwijanie historii, a TAB dopelnianie.
if grep -vE '^[[:space:]]*(#|$)' "$src" | grep -nP '\t|!'; then
  echo "BLAD: $src nie moze zawierac TAB ani '!' (patrz linie wyzej)" >&2
  exit 1
fi

{
  echo "REM Aktualizacja systemu Linux - Flipper Zero BadUSB"
  echo "REM Wygenerowano z linux_update.sh ($(date +%F))"
  echo "REM Wymaga: skrot Ctrl+Alt+T otwierajacy terminal, uklad klawiatury US / Polski (programisty)"
  echo "DELAY 1000"
  echo "CTRL-ALT t"
  echo "DELAY 2000"
  echo "STRING cat > ~/linux_update.sh <<'FLIPPER_EOF'"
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
  echo "STRING clear; bash ~/linux_update.sh; rm -f ~/linux_update.sh"
  echo "ENTER"
} > "$out"
echo "Zapisano $out"
