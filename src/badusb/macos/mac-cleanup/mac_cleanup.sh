#!/bin/bash
# Sprzatanie macOS: Homebrew, dane Xcode, podglad Quick Look, stare logi;
# cache aplikacji i kosz tylko po potwierdzeniu. Nie wymaga sudo.
# Dziala z /bin/bash 3.2 z macOS.
set -u
# Plik jest tymczasowy - usun go od razu (bash ma go juz otwartego)
rm -f -- "$0"
echo "== Sprzatanie: macOS $(sw_vers -productVersion) =="
bledy=0
krok() {
  echo
  echo "-> $*"
  "$@" || { echo "BLAD: $*"; bledy=$((bledy+1)); }
}
wolne() { df -Pk "$HOME" 2>/dev/null | awk 'NR == 2 { print $4 }'; }
rozmiar() { du -sh "$1" 2>/dev/null | cut -f1; }
pytaj() {
  printf '%s [t/N]: ' "$1"
  read -r odp
  case "$odp" in [tTyY]*) return 0 ;; esac
  return 1
}
przed=$(wolne)

# Homebrew: stare wersje, pobrane paczki, nieuzywane zaleznosci
brew=""
if command -v brew >/dev/null; then
  brew=$(command -v brew)
elif [ -x /opt/homebrew/bin/brew ]; then
  brew=/opt/homebrew/bin/brew
elif [ -x /usr/local/bin/brew ]; then
  brew=/usr/local/bin/brew
fi
if [ -n "$brew" ]; then
  krok "$brew" autoremove
  krok "$brew" cleanup --prune=all
fi

# Xcode: pliki posrednie kompilacji i niedostepne symulatory (tylko z Xcode -
# bez niego xcrun otworzylby okno instalacji narzedzi)
dd="$HOME/Library/Developer/Xcode/DerivedData"
if [ -d "$dd" ]; then
  echo
  echo "-> Xcode DerivedData ($(rozmiar "$dd"))"
  rm -rf "$dd"
fi
case "$(xcode-select -p 2>/dev/null)" in
  *Xcode*.app*) krok xcrun simctl delete unavailable ;;
esac

# Podglad Quick Look - odtworzy sie sam
krok qlmanage -r cache

# Logi programow starsze niz 30 dni
if [ -d "$HOME/Library/Logs" ]; then
  echo
  echo "-> logi starsze niz 30 dni (~/Library/Logs)"
  find "$HOME/Library/Logs" -type f -mtime +30 -delete 2>/dev/null
fi

# Cache aplikacji - po potwierdzeniu; czesc katalogow systemowych jest chroniona
c="$HOME/Library/Caches"
if [ -d "$c" ]; then
  echo
  if pytaj "Wyczyscic cache aplikacji ($(rozmiar "$c"))? Najpierw zamknij programy."; then
    echo "-> ~/Library/Caches"
    find "$c" -mindepth 1 -maxdepth 1 -exec rm -rf {} + 2>/dev/null
    echo "   gotowe (katalogi chronione przez macOS zostaly pominiete)"
  else
    echo "Cache pozostawiony"
  fi
fi

# Kosz - po potwierdzeniu, przez Findera (Terminal bez pelnego dostepu do dysku
# nie widzi ~/.Trash). macOS moze zapytac o zgode na sterowanie Finderem.
echo
if pytaj "Oproznic kosz? Plikow nie da sie potem odzyskac."; then
  krok osascript -e 'tell application "Finder" to empty trash'
else
  echo "Kosz pozostawiony"
fi

po=$(wolne)
echo
if [ -n "$przed" ] && [ -n "$po" ]; then
  echo "Zwolniono: $(( (po - przed) / 1024 )) MB (wolne: $(( po / 1024 )) MB)"
fi
if [ "$bledy" -eq 0 ]; then
  echo "== Gotowe: system posprzatany =="
else
  echo "== Zakonczono z bledami: $bledy =="
fi
