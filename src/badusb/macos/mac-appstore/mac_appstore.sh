#!/bin/bash
# Naprawa App Store macOS (odpowiednik naprawy Sklepu Microsoft):
#   zamkniecie App Store i procesow pobierania, usuniecie cache App Store,
#   kontrola miejsca i zegara, lista aktualizacji (mas - instalacja po
#   potwierdzeniu), ponowne otwarcie App Store.
# Dziala z /bin/bash 3.2 z macOS. Nie wymaga hasla sudo.
set -u
pytaj() {
  printf '%s [t/N]: ' "$1"
  read -r odp || return 1
  case "$odp" in [tTyY]*) return 0 ;; esac
  return 1
}
brew=""
znajdz_brew() {
  local b
  brew=""
  for b in "$(command -v brew 2>/dev/null)" /opt/homebrew/bin/brew /usr/local/bin/brew; do
    if [ -n "$b" ] && [ -x "$b" ]; then brew=$b; PATH="$(dirname "$b"):$PATH"; return 0; fi
  done
  return 1
}
znajdz_brew
# wymagaj KOMENDA FORMULA "do czego" - instalacja przez Homebrew po potwierdzeniu
# (gdy nie ma Homebrew, najpierw proponuje jego instalacje)
wymagaj() {
  command -v "$1" >/dev/null && return 0
  echo "   Brak programu $1 ($3)."
  if [ -z "$brew" ]; then
    echo "   Instaluje sie go przez Homebrew (menedzer programow, brew.sh), ktorego tu nie ma."
    pytaj "   Zainstalowac Homebrew (oficjalny instalator, zapyta o haslo; kilka minut)?" || return 1
    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)" || return 1
    znajdz_brew || return 1
  fi
  pytaj "   Zainstalowac $2 przez Homebrew?" || return 1
  "$brew" install "$2" && command -v "$1" >/dev/null
}
echo "== Naprawa App Store: macOS $(sw_vers -productVersion) =="

echo
echo "-> Diagnoza"
wolne=$(df -Pk / | awk 'NR == 2 { print int($4 / 1024 / 1024) }')
echo "   wolne miejsce: ${wolne} GB"
[ "${wolne:-0}" -lt 10 ] && echo "   UWAGA: malo miejsca - pobieranie aplikacji moze sie zawieszac"
if curl -sS -m 8 -o /dev/null https://apps.apple.com/ 2>/dev/null; then echo "   apps.apple.com: dostepny"
else echo "   apps.apple.com: NIEDOSTEPNY - najpierw napraw siec (reset-sieci-mac.txt)"; fi

echo
echo "-> Zamykanie App Store i procesow pobierania"
osascript -e 'quit app "App Store"' >/dev/null 2>&1
sleep 1
for p in "App Store" appstoreagent storedownloadd storeaccountd storeassetd commerce storeuid; do
  killall "$p" 2>/dev/null && echo "   zamkniety: $p"
done
echo "   (procesy systemowe uruchomia sie same, gdy beda potrzebne)"

echo
echo "-> Cache App Store"
tmpc=$(getconf DARWIN_USER_CACHE_DIR 2>/dev/null)
n=0
for c in "$HOME/Library/Caches/com.apple.appstore" "$HOME/Library/Caches/com.apple.appstoreagent" \
         "$HOME/Library/Caches/com.apple.storeuid" "$HOME/Library/Caches/com.apple.commerce" \
         "${tmpc}com.apple.appstore" "${tmpc}com.apple.appstoreagent" "${tmpc}com.apple.commerce"; do
  [ -e "$c" ] || continue
  rm -rf "$c" 2>/dev/null && { echo "   usunieto: $c"; n=$((n+1)); }
done
[ "$n" -eq 0 ] && echo "   brak cache do usuniecia"

echo
if wymagaj mas mas "lista aktualizacji z App Store w terminalu"; then
  echo "-> Aktualizacje z App Store (mas outdated)"
  wynik=$(mas outdated 2>&1)
  if [ -n "$wynik" ]; then printf '%s\n' "$wynik" | sed 's/^/   /'; else echo "   brak aktualizacji"; fi
  konto=$(mas account 2>/dev/null)
  [ -n "$konto" ] && echo "   konto App Store: zalogowane"
fi

echo
echo "-> Otwieranie App Store"
open -a "App Store" 2>/dev/null && echo "   otwarty - pierwsze uruchomienie moze potrwac dluzej"

echo
echo "== Gotowe =="
echo "Pobieranie dalej wisi: w App Store wybierz Sklep > Wyloguj, uruchom ponownie Maca i zaloguj sie znowu."
echo "Aktualizacje systemu (nie App Store): reset-aktualizacji-mac.txt."
