#!/bin/bash
# Aktualizacja macOS: Homebrew, aplikacje z App Store (mas), system
# (softwareupdate). Prosi o haslo sudo. Dziala z /bin/bash 3.2 z macOS.
set -u
# Plik jest tymczasowy - usun go od razu (bash ma go juz otwartego)
rm -f -- "$0"
echo "== Aktualizacja: macOS $(sw_vers -productVersion) ($(uname -m)) =="
bledy=0
restart=0
krok() {
  echo
  echo "-> $*"
  "$@" || { echo "BLAD: $*"; bledy=$((bledy+1)); }
}
# Homebrew (nie jako root)
brew=""
if command -v brew >/dev/null; then
  brew=$(command -v brew)
elif [ -x /opt/homebrew/bin/brew ]; then
  brew=/opt/homebrew/bin/brew
elif [ -x /usr/local/bin/brew ]; then
  brew=/usr/local/bin/brew
fi
if [ -n "$brew" ]; then
  krok "$brew" update
  krok "$brew" upgrade
  krok "$brew" cleanup
fi
# Aplikacje z App Store - tylko z narzedziem mas
mas=""
if command -v mas >/dev/null; then
  mas=$(command -v mas)
elif [ -n "$brew" ] && [ -x "$(dirname "$brew")/mas" ]; then
  mas="$(dirname "$brew")/mas"
fi
if [ -n "$mas" ]; then
  krok "$mas" upgrade
else
  echo
  echo "-> App Store: otworz App Store > Uaktualnienia (albo zainstaluj: brew install mas)"
fi
# System na koncu - aktualizacje macOS instaluja sie podczas restartu
echo
echo "-> Szukanie aktualizacji systemu (moze potrwac kilka minut)"
lista=$(softwareupdate -l 2>&1)
printf '%s\n' "$lista"
# Kazda pozycja: "* Label: X" i linia "Title: T, Version: V, ... Action: restart".
# Wynik awk: "R|etykieta" (restart), "-|etykieta" albo "POMIN|etykieta"
# (nowa wersja macOS - nie instalujemy jej automatycznie).
glowna=$(sw_vers -productVersion | cut -d. -f1)
wybor=$(printf '%s\n' "$lista" | awk -v g="$glowna" '
  /^\* Label: / { label = $0; sub(/^\* Label: /, "", label); next }
  length(label) > 0 && /Title:/ {
    t = $0; sub(/^.*Title: /, "", t); sub(/, Version:.*$/, "", t)
    v = $0; sub(/^.*Version: /, "", v); sub(/,.*$/, "", v)
    split(v, p, ".")
    if (t ~ /^macOS/ && p[1] + 0 > g + 0) print "POMIN|" label
    else if ($0 ~ /restart/) print "R|" label
    else print "-|" label
    label = ""
  }')
n=0
while IFS='|' read -r typ etykieta; do
  [ -n "$etykieta" ] || continue
  if [ "$typ" = "POMIN" ]; then
    echo "Pomijam nowa wersje systemu: $etykieta (Ustawienia > Ogolne > Uaktualnienia)"
    continue
  fi
  [ "$typ" = "R" ] && restart=1
  etykiety[n]=$etykieta
  n=$((n+1))
done <<< "$wybor"
if [ "$n" -gt 0 ]; then
  echo "Haslo: wpisz haslo swojego konta (administratora)"
  krok sudo softwareupdate -i "${etykiety[@]}"
else
  echo "Brak aktualizacji systemu do zainstalowania"
fi
echo
if [ "$bledy" -eq 0 ]; then
  echo "== Gotowe: system zaktualizowany =="
else
  echo "== Zakonczono z bledami: $bledy =="
fi
if [ "$restart" -eq 1 ]; then
  echo "UWAGA: wymagany restart - aktualizacje systemu instaluja sie podczas restartu"
  printf 'Uruchomic ponownie teraz? [t/N]: '
  read -r odp
  case "$odp" in
    [tTyY]*) sudo shutdown -r now ;;
  esac
fi
