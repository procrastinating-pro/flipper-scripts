#!/bin/bash
# Naprawa centrum oprogramowania Linux (odpowiednik naprawy Sklepu Microsoft):
#   Flatpak (naprawa, metadane, Flathub - dodanie po potwierdzeniu),
#   PackageKit, metadane AppStream, Snap (zawieszone operacje), cache
#   GNOME Software / KDE Discover / Mint / Snap Store.
# Brakujacy Flatpak instaluje po potwierdzeniu. Prosi o haslo sudo.
set -u
export PATH="$PATH:/usr/local/sbin:/usr/sbin:/sbin"
[ -r /etc/os-release ] && . /etc/os-release
pytaj() {
  printf '%s [t/N]: ' "$1"
  read -r odp || return 1
  case "$odp" in [tTyY]*) return 0 ;; esac
  return 1
}
pm=""
if [ -e /run/ostree-booted ]; then pm=ostree
elif command -v apt-get >/dev/null; then pm=apt
elif command -v dnf >/dev/null; then pm=dnf
elif command -v pacman >/dev/null; then pm=pacman
elif command -v zypper >/dev/null; then pm=zypper
elif command -v apk >/dev/null; then pm=apk
fi
zainstaluj() {
  case "$pm" in
    apt)
      # Jedno zepsute repozytorium (np. stare PPA) nie moze blokowac instalacji z pozostalych
      if ! sudo apt-get update -qq; then
        echo "   UWAGA: czesc repozytoriow nie dziala (wyzej) - instaluje z pozostalych."
        echo "   Naprawa repozytoriow: naprawa-repozytoriow-linux.txt"
      fi
      sudo apt-get install -y "$@" ;;
    dnf) sudo dnf install -y --setopt=skip_if_unavailable=True "$@" ;;
    pacman) sudo pacman -S --needed --noconfirm "$@" ;;
    zypper) sudo zypper --non-interactive install "$@" ;;
    apk) sudo apk add "$@" ;;
    ostree) echo "   System niezmienny (rpm-ostree): sudo rpm-ostree install $* i restart"; return 1 ;;
    *) echo "   Nieznany menedzer pakietow - zainstaluj recznie: $*"; return 1 ;;
  esac
}
# wymagaj KOMENDA "do czego" [apt=PAKIET dnf=PAKIET ...]  (domyslny pakiet = komenda, kilka: a+b)
wymagaj() {
  local kom=$1 opis=$2 pak=$1 p
  shift 2
  command -v "$kom" >/dev/null && return 0
  for p in "$@"; do case "$p" in "$pm="*) pak=${p#*=} ;; esac; done
  pak=${pak//+/ }
  echo "   Brak programu $kom ($opis)."
  pytaj "   Zainstalowac pakiet: $pak?" || return 1
  # shellcheck disable=SC2086
  zainstaluj $pak && command -v "$kom" >/dev/null
}
echo "== Naprawa centrum oprogramowania: ${PRETTY_NAME:-Linux} =="
bledy=0

echo "Haslo: wpisz haslo swojego konta (sudo)"
sudo -v || { echo "BLAD: bez sudo naprawa nie jest mozliwa"; exit 1; }

echo
echo "-> Wykryte programy"
for p in gnome-software plasma-discover snap-store mintinstall pamac-manager; do
  command -v "$p" >/dev/null && echo "   $p"
done
command -v flatpak >/dev/null && echo "   flatpak $(flatpak --version 2>/dev/null | awk '{ print $2 }')"
command -v snap >/dev/null && echo "   snap"

echo
echo "-> Zamykanie centrum oprogramowania i czyszczenie jego cache"
command -v gnome-software >/dev/null && gnome-software --quit >/dev/null 2>&1
pkill -x gnome-software 2>/dev/null; pkill -x plasma-discover 2>/dev/null; pkill -f snap-store 2>/dev/null; pkill -f mintinstall 2>/dev/null
sleep 1
for c in "$HOME/.cache/gnome-software" "$HOME/.cache/discover" "$HOME/.cache/plasma-discover" "$HOME/.cache/mintinstall"; do
  [ -d "$c" ] && rm -rf "$c" && echo "   usunieto $c"
done

# ------------------------------------------------ FLATPAK ---
if ! command -v flatpak >/dev/null; then
  if [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ] && [ "$pm" != ostree ]; then
    echo
    echo "Brak Flatpaka (najwiekszy wybor aplikacji: Flathub)."
    pytaj "Zainstalowac Flatpak?" && zainstaluj flatpak
  fi
fi
if command -v flatpak >/dev/null; then
  echo
  echo "-> Flatpak: naprawa (flatpak repair)"
  sudo flatpak repair 2>&1 | tail -n 3 | sed 's/^/   /'
  flatpak repair --user >/dev/null 2>&1
  if ! flatpak remotes --columns=name 2>/dev/null | grep -qx flathub; then
    echo "   Brak repozytorium Flathub."
    if pytaj "   Dodac Flathub (flathub.org)?"; then
      sudo flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo && echo "   dodano Flathub" || bledy=$((bledy+1))
    fi
  fi
  echo "-> Flatpak: metadane aplikacji (appstream)"
  if flatpak update --appstream -y >/dev/null 2>&1; then echo "   OK"; else echo "   BLAD: flatpak update --appstream"; bledy=$((bledy+1)); fi
  sudo flatpak uninstall --unused -y >/dev/null 2>&1
fi

# ------------------------------------------------ PACKAGEKIT, APPSTREAM ---
if systemctl list-unit-files packagekit.service >/dev/null 2>&1 && systemctl cat packagekit.service >/dev/null 2>&1; then
  echo
  echo "-> PackageKit (zaplecze GNOME Software i Discover)"
  sudo systemctl restart packagekit 2>/dev/null && echo "   zrestartowany"
  if command -v pkcon >/dev/null; then
    sudo pkcon refresh force >/dev/null 2>&1 && echo "   metadane odswiezone (pkcon refresh force)" || { echo "   BLAD: pkcon refresh force - sprawdz repozytoria (naprawa-repozytoriow-linux.txt)"; bledy=$((bledy+1)); }
  fi
fi
if command -v appstreamcli >/dev/null; then
  sudo appstreamcli refresh-cache --force >/dev/null 2>&1 && echo "   AppStream: cache odbudowany"
fi

# ------------------------------------------------ SNAP ---
if command -v snap >/dev/null; then
  echo
  echo "-> Snap"
  wiszace=$(snap changes 2>/dev/null | awk '$2 == "Doing" || $2 == "Do" { print $1 }')
  for id in $wiszace; do
    snap changes 2>/dev/null | awk -v i="$id" '$1 == i' | sed 's/^/   /'
    pytaj "   Zawieszona operacja snap nr $id (powyzej). Przerwac?" && sudo snap abort "$id"
  done
  sudo systemctl restart snapd 2>/dev/null && echo "   snapd zrestartowany"
  if snap list snap-store >/dev/null 2>&1; then
    sudo snap refresh snap-store >/dev/null 2>&1 && echo "   snap-store zaktualizowany"
  fi
fi

echo
if [ "$bledy" -eq 0 ]; then echo "== Gotowe: centrum oprogramowania naprawione =="
else echo "== Zakonczono z bledami: $bledy =="; fi
echo "Otworz centrum oprogramowania ponownie - pierwsze uruchomienie moze potrwac dluzej (buduje cache)."
echo "Jesli dalej nie dziala, problem jest zwykle w repozytoriach: naprawa-repozytoriow-linux.txt."
