#!/bin/bash
# Reset kolejki drukarki Linux (CUPS):
#   brakujacy CUPS instaluje po potwierdzeniu, uruchamia usluge, pokazuje
#   drukarki i zadania, usuwa zawieszone zadania, wznawia wstrzymane drukarki,
#   restartuje CUPS; strona testowa tylko po potwierdzeniu.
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
echo "== Reset kolejki drukarki (CUPS): ${PRETTY_NAME:-Linux} =="
bledy=0

echo "Haslo: wpisz haslo swojego konta (sudo)"
sudo -v || { echo "BLAD: bez sudo reset nie jest mozliwy"; exit 1; }

if ! command -v lpstat >/dev/null || ! systemctl cat cups.service >/dev/null 2>&1; then
  echo
  echo "Brak systemu drukowania CUPS."
  case "$pm" in pacman) pak="cups cups-filters" ;; *) pak="cups" ;; esac
  # shellcheck disable=SC2086
  pytaj "Zainstalowac go (pakiet: $pak)?" && zainstaluj $pak
  command -v lpstat >/dev/null || { echo "Bez CUPS nie da sie drukowac - koncze."; exit 1; }
fi
if ! systemctl is-active -q cups 2>/dev/null; then
  echo
  echo "Usluga CUPS nie dziala."
  if pytaj "Uruchomic ja (i wlaczyc przy starcie systemu)?"; then
    sudo systemctl enable --now cups || { echo "BLAD: nie udalo sie uruchomic CUPS"; exit 1; }
  else
    exit 1
  fi
fi

drukarki() {
  local d st z dom
  dom=$(LC_ALL=C lpstat -d 2>/dev/null | awk -F': ' '{ print $2 }')
  LC_ALL=C lpstat -p 2>/dev/null | awk '/^printer / { print $2 }' | while read -r d; do
    st=$(LC_ALL=C lpstat -p "$d" 2>/dev/null | head -1 | sed -E 's/^printer [^ ]+ //')
    z=$(lpstat -o "$d" 2>/dev/null | wc -l)
    printf '   %s%s - %s, zadan w kolejce: %s\n' "$d" "$([ "$d" = "$dom" ] && echo ' (domyslna)')" "$st" "$z"
  done
  LC_ALL=C lpstat -p 2>/dev/null | grep -q '^printer' || echo "   brak drukarek - dodaj ja w Ustawieniach > Drukarki"
}

echo
echo "-> Drukarki przed resetem"
drukarki

echo
echo "-> Usuwanie zadan z kolejki"
n=$(lpstat -o 2>/dev/null | wc -l)
sudo cancel -a -x 2>/dev/null || sudo cancel -a 2>/dev/null
sudo systemctl stop cups cups.socket 2>/dev/null
spool=/var/spool/cups
pliki=$(sudo find "$spool" -maxdepth 1 -type f -name '[cd][0-9]*' 2>/dev/null | wc -l)
sudo find "$spool" -maxdepth 1 -type f -name '[cd][0-9]*' -delete 2>/dev/null
sudo find "$spool/tmp" -mindepth 1 -delete 2>/dev/null
echo "   anulowano zadan: $n, usunieto plikow z kolejki: $pliki"

echo
echo "-> Uruchamianie CUPS"
if sudo systemctl start cups; then echo "   dziala"; else echo "BLAD: CUPS nie wstal"; bledy=$((bledy+1)); fi
sleep 2

echo
echo "-> Wznawianie wstrzymanych drukarek"
w=0
for d in $(LC_ALL=C lpstat -p 2>/dev/null | awk '/^printer / && / disabled/ { print $2 }'); do
  sudo cupsenable "$d" && echo "   $d: wznowiona"; w=$((w+1))
done
for d in $(LC_ALL=C lpstat -a 2>/dev/null | awk '/not accepting/ { print $1 }'); do
  sudo cupsaccept "$d" && echo "   $d: przyjmuje zadania"; w=$((w+1))
done
[ "$w" -eq 0 ] && echo "   wszystkie drukarki byly aktywne"

echo
echo "-> Drukarki po resecie"
drukarki

dom=$(LC_ALL=C lpstat -d 2>/dev/null | awk -F': ' '/destination/ { print $2 }')
if [ -n "$dom" ]; then
  echo
  if pytaj "Wydrukowac strone testowa na drukarce domyslnej ($dom)?"; then
    test=/usr/share/cups/data/testprint
    if [ -f "$test" ]; then lp -d "$dom" "$test" >/dev/null && echo "   wyslana"
    else printf 'Strona testowa - %s\n%s\n' "$(date)" "$(hostname)" | lp -d "$dom" >/dev/null && echo "   wyslana"; fi
  fi
fi

echo
if [ "$bledy" -eq 0 ]; then echo "== Gotowe: kolejka drukarki wyczyszczona =="; else echo "== Zakonczono z bledami: $bledy =="; fi
echo "Drukarka offline: sprawdz zasilanie, kabel albo Wi-Fi drukarki. Panel CUPS: http://localhost:631"
