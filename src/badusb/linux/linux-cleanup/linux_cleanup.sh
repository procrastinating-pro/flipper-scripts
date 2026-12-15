#!/bin/bash
# Sprzatanie systemu Linux: cache i nieuzywane pakiety, stare logi, nieuzywane
# Flatpaki i stare wersje Snapow, miniatury; kosz tylko po potwierdzeniu.
# Usuwa wylacznie dane, ktore system i programy odtworza same. Prosi o haslo sudo.
set -u
[ -r /etc/os-release ] && . /etc/os-release
echo "== Sprzatanie: ${PRETTY_NAME:-Linux} =="
bledy=0
krok() {
  echo
  echo "-> $*"
  "$@" || { echo "BLAD: $*"; bledy=$((bledy+1)); }
}
# Wolne miejsce w KB
wolne() { df -Pk "$1" 2>/dev/null | awk 'NR == 2 { print $4 }'; }
przed_root=$(wolne /)
przed_home=$(wolne "$HOME")

# Menedzer pakietow: nieuzywane zaleznosci (na Debianie/Ubuntu tez stare jadra) i cache
if [ -e /run/ostree-booted ] && command -v rpm-ostree >/dev/null; then
  krok rpm-ostree cleanup --base --repomd
elif command -v apt-get >/dev/null; then
  krok sudo apt-get -y autoremove --purge
  krok sudo apt-get clean
elif command -v dnf >/dev/null; then
  krok sudo dnf -y autoremove
  krok sudo dnf clean all
elif command -v pacman >/dev/null; then
  if command -v paccache >/dev/null; then
    krok sudo paccache -rk2
    krok sudo paccache -ruk0
  else
    krok sudo pacman -Sc --noconfirm
  fi
  sieroty=$(pacman -Qdtq 2>/dev/null | wc -l)
  if [ "$sieroty" -gt 0 ]; then
    echo "INFO: osierocone pakiety: $sieroty (sprawdz: pacman -Qdt, usun recznie: sudo pacman -Rns \$(pacman -Qdtq))"
  fi
elif command -v zypper >/dev/null; then
  krok sudo zypper --non-interactive clean --all
elif command -v apk >/dev/null; then
  echo
  echo "-> apk: brak cache do czyszczenia (pomijam)"
else
  echo "UWAGA: nieznany menedzer pakietow - pomijam"
fi

# Logi systemd: zostaw ostatnie 4 tygodnie, najwyzej 500 MB
if command -v journalctl >/dev/null; then
  krok sudo journalctl --vacuum-time=4weeks --vacuum-size=500M
fi

if command -v flatpak >/dev/null; then
  krok flatpak uninstall --unused -y
fi

# Snap trzyma poprzednie wersje pakietow (wylaczone) - usun je
if command -v snap >/dev/null; then
  echo
  echo "-> stare wersje Snapow"
  snap list --all 2>/dev/null | awk '/disabled/ { print $1, $3 }' |
    while read -r nazwa wersja; do
      echo "   usuwam $nazwa (wersja $wersja)"
      sudo snap remove "$nazwa" --revision="$wersja" || echo "BLAD: snap remove $nazwa"
    done
fi

# Miniatury obrazow - odtworza sie same
if [ -d "$HOME/.cache/thumbnails" ]; then
  echo
  echo "-> miniatury ($(du -sh "$HOME/.cache/thumbnails" 2>/dev/null | cut -f1))"
  rm -rf "$HOME/.cache/thumbnails"
fi

# Kosz - tylko po potwierdzeniu
kosz="$HOME/.local/share/Trash"
if [ -d "$kosz/files" ] && [ -n "$(ls -A "$kosz/files" 2>/dev/null)" ]; then
  echo
  printf 'Oproznic kosz (%s)? Plikow nie da sie potem odzyskac. [t/N]: ' "$(du -sh "$kosz" 2>/dev/null | cut -f1)"
  read -r odp
  case "$odp" in
    [tTyY]*)
      if command -v gio >/dev/null; then
        krok gio trash --empty
      else
        krok find "$kosz/files" "$kosz/info" -mindepth 1 -delete
      fi
      ;;
    *) echo "Kosz pozostawiony" ;;
  esac
fi

# Podsumowanie
po_root=$(wolne /)
po_home=$(wolne "$HOME")
echo
if [ -n "$przed_root" ] && [ -n "$po_root" ]; then
  echo "Zwolniono na /: $(( (po_root - przed_root) / 1024 )) MB (wolne: $(( po_root / 1024 )) MB)"
fi
home_mnt=$(df -P "$HOME" 2>/dev/null | awk 'NR == 2 { print $6 }')
if [ "$home_mnt" = "/" ]; then
  :
elif [ -n "$przed_home" ] && [ -n "$po_home" ]; then
  echo "Zwolniono w $HOME: $(( (po_home - przed_home) / 1024 )) MB (wolne: $(( po_home / 1024 )) MB)"
fi
if [ "$bledy" -eq 0 ]; then
  echo "== Gotowe: system posprzatany =="
else
  echo "== Zakonczono z bledami: $bledy =="
fi
