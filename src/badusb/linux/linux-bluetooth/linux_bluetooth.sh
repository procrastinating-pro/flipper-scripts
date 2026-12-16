#!/bin/bash
# Reset Bluetooth Linux:
#   brakujace BlueZ instaluje po potwierdzeniu, uruchamia usluge, odblokowuje
#   Bluetooth (rfkill), wlacza adapter, restartuje usluge; ponowne zaladowanie
#   sterownika i usuniecie sparowanego urzadzenia tylko po potwierdzeniu.
# Prosi o haslo sudo.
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
echo "== Reset Bluetooth: ${PRETTY_NAME:-Linux} =="
bledy=0

echo "Haslo: wpisz haslo swojego konta (sudo)"
sudo -v || { echo "BLAD: bez sudo reset nie jest mozliwy"; exit 1; }

if ! command -v bluetoothctl >/dev/null; then
  echo
  echo "Brak BlueZ (obsluga Bluetooth)."
  case "$pm" in pacman) pak="bluez bluez-utils" ;; *) pak="bluez" ;; esac
  # shellcheck disable=SC2086
  pytaj "Zainstalowac go (pakiet: $pak)?" && zainstaluj $pak
  command -v bluetoothctl >/dev/null || { echo "Bez BlueZ nie da sie uzywac Bluetooth - koncze."; exit 1; }
fi
if ! systemctl is-active -q bluetooth 2>/dev/null; then
  echo
  echo "Usluga Bluetooth nie dziala."
  pytaj "Uruchomic ja (i wlaczyc przy starcie systemu)?" && sudo systemctl enable --now bluetooth
fi

if command -v rfkill >/dev/null; then
  if rfkill list bluetooth 2>/dev/null | grep -qi 'soft blocked: yes'; then
    echo
    echo "Bluetooth jest wylaczony programowo (rfkill)."
    pytaj "Odblokowac?" && sudo rfkill unblock bluetooth && echo "   odblokowany"
  fi
  rfkill list bluetooth 2>/dev/null | grep -qi 'hard blocked: yes' && echo "UWAGA: Bluetooth wylaczony sprzetowo (przelacznik lub klawisz Fn w laptopie)"
fi

bt() { timeout 10 bluetoothctl "$@" 2>/dev/null; }
adapter() {
  if ! bt list | grep -q '^Controller'; then echo "   brak adaptera Bluetooth"; return 1; fi
  bt show | awk -F': ' '/Name:|Powered:|Discoverable:|Pairable:/ { gsub(/^\t/, ""); printf "   %s: %s\n", $1, $2 }'
}
echo
echo "-> Adapter"
if ! adapter; then
  echo "   System nie widzi adaptera - sterownik lub firmware. Bledy w dzienniku jadra:"
  sudo journalctl -k -b --no-pager 2>/dev/null | grep -iE 'bluetooth|btusb|hci' | grep -iE 'fail|error|timeout' | tail -5 | sed 's/^/     /'
fi
if bt show | grep -q 'Powered: no'; then bt power on >/dev/null && echo "   adapter wlaczony"; fi

echo
echo "-> Restart uslugi Bluetooth"
sudo systemctl restart bluetooth && sleep 3 && echo "   zrestartowana"
bt power on >/dev/null 2>&1

if ! bt list | grep -q '^Controller' || pytaj "Zaladowac ponownie sterownik Bluetooth (btusb - pomaga, gdy adapter sie zawiesil)?"; then
  if lsmod | grep -q '^btusb'; then
    sudo modprobe -r btusb && sleep 2 && sudo modprobe btusb && sleep 3 && echo "   sterownik btusb zaladowany ponownie" || { echo "BLAD: btusb"; bledy=$((bledy+1)); }
    bt power on >/dev/null 2>&1
  else
    echo "   sterownik btusb nie jest uzywany - pomijam"
  fi
fi

echo
echo "-> Adapter po resecie"
adapter

echo
echo "-> Sparowane urzadzenia"
lista=$(bt devices Paired); [ -n "$lista" ] || lista=$(bt paired-devices)
if [ -z "$lista" ]; then
  echo "   brak"
else
  i=0
  printf '%s\n' "$lista" | while read -r _ mac nazwa; do
    i=$((i+1))
    pol=$(bt info "$mac" | awk -F': ' '/Connected:/ { print $2 }')
    printf '   %d) %s  %s  (polaczone: %s)\n' "$i" "$mac" "$nazwa" "${pol:-?}"
  done
  echo
  echo "Urzadzenie, ktore nie chce sie polaczyc, czesto pomaga usunac i sparowac od nowa."
  printf 'Numer urzadzenia do usuniecia (Enter = zadne): '
  read -r nr || nr=""
  case "$nr" in
    ''|*[!0-9]*) ;;
    *)
      linia=$(printf '%s\n' "$lista" | sed -n "${nr}p")
      mac=$(printf '%s' "$linia" | awk '{ print $2 }')
      if [ -n "$mac" ] && pytaj "   Usunac $(printf '%s' "$linia" | cut -d' ' -f3-) ($mac)?"; then
        bt remove "$mac" >/dev/null && echo "   usuniete - wlacz parowanie na urzadzeniu i dodaj je w Ustawieniach > Bluetooth"
      fi ;;
  esac
fi

echo
if [ "$bledy" -eq 0 ]; then echo "== Gotowe: Bluetooth zrestartowany =="; else echo "== Zakonczono z bledami: $bledy =="; fi
echo "Sluchawki bez dzwieku po polaczeniu: uruchom reset-dzwieku-linux.txt."
