#!/bin/bash
# Aktualizacja systemu Linux: wykrywa menedzer pakietow i aktualizuje
# system oraz Flatpak/Snap. Prosi o haslo sudo.
set -u
[ -r /etc/os-release ] && . /etc/os-release
echo "== Aktualizacja: ${PRETTY_NAME:-Linux} =="
bledy=0
krok() {
  echo
  echo "-> $*"
  "$@" || { echo "BLAD: $*"; bledy=$((bledy+1)); }
}
if [ -e /run/ostree-booted ] && command -v rpm-ostree >/dev/null; then
  krok rpm-ostree upgrade
elif command -v apt-get >/dev/null; then
  krok sudo apt-get update
  krok sudo apt-get -y full-upgrade
  krok sudo apt-get -y autoremove
elif command -v dnf >/dev/null; then
  krok sudo dnf -y upgrade --refresh
elif command -v pacman >/dev/null; then
  krok sudo pacman -Syu
elif command -v zypper >/dev/null; then
  krok sudo zypper --non-interactive refresh
  case "${ID:-}" in
    *tumbleweed*|*slowroll*) krok sudo zypper --non-interactive dup ;;
    *) krok sudo zypper --non-interactive update ;;
  esac
elif command -v apk >/dev/null; then
  krok sudo apk update
  krok sudo apk upgrade
else
  echo "BLAD: nieznany menedzer pakietow"
  bledy=$((bledy+1))
fi
if command -v flatpak >/dev/null; then
  krok flatpak update -y
fi
if command -v snap >/dev/null; then
  krok sudo snap refresh
fi
echo
# Restart: flaga Debiana/Ubuntu albo brak modulow dzialajacego jadra (nowe jadro)
k=$(uname -r)
if [ -f /var/run/reboot-required ]; then
  echo "UWAGA: wymagany restart systemu"
elif [ -d "/usr/lib/modules/$k" ] || [ -d "/lib/modules/$k" ]; then
  :
else
  echo "UWAGA: wymagany restart systemu (zaktualizowano jadro)"
fi
if [ "$bledy" -eq 0 ]; then
  echo "== Gotowe: system zaktualizowany =="
else
  echo "== Zakonczono z bledami: $bledy =="
fi
