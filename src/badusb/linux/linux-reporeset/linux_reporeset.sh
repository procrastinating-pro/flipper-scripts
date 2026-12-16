#!/bin/bash
# Naprawa repozytoriow i menedzera pakietow Linux (odpowiednik resetu Windows Update):
#   zegar, wolne miejsce, odswiezenie list pakietow z rozpoznaniem bledow
#   (uszkodzone listy, brak kluczy, niedzialajace repozytoria), przebudowa
#   cache, klucze i mirrory (Arch, Manjaro); wylaczenie zepsutego
#   repozytorium i kazda ciezsza zmiana tylko po potwierdzeniu.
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
echo "== Naprawa repozytoriow: ${PRETTY_NAME:-Linux} ($pm) =="
bledy=0
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT

echo "Haslo: wpisz haslo swojego konta (sudo)"
sudo -v || { echo "BLAD: bez sudo naprawa nie jest mozliwa"; exit 1; }

echo
echo "-> Warunki"
if command -v timedatectl >/dev/null; then
  sync=$(timedatectl show -p NTPSynchronized --value 2>/dev/null)
  echo "   zegar: $(date '+%Y-%m-%d %H:%M'), synchronizacja z internetem: ${sync:-?}"
  [ "$sync" = no ] && echo "   UWAGA: zly czas psuje sprawdzanie podpisow repozytoriow - wlacz: sudo timedatectl set-ntp true"
fi
wolne=$(df -Pm /var 2>/dev/null | awk 'NR == 2 { print $4 }')
echo "   wolne miejsce w /var: ${wolne:-?} MB"
[ "${wolne:-9999}" -lt 1000 ] && echo "   UWAGA: malo miejsca - zwolnij je (sprzatanie-linux.txt)"
if getent ahostsv4 archive.ubuntu.com >/dev/null 2>&1 || getent ahostsv4 fedoraproject.org >/dev/null 2>&1; then
  echo "   internet / DNS: OK"
else
  echo "   UWAGA: brak DNS - najpierw napraw siec (reset-sieci-linux.txt)"
fi

# Blokady apt/dpkg trzyma tylko trwajaca instalacja. Nie wystarczy nazwa procesu:
# unattended-upgrade-shutdown dziala stale, czeka na wylaczenie komputera i nic nie blokuje.
apt_zajety() {
  if command -v fuser >/dev/null; then
    sudo fuser /var/lib/dpkg/lock-frontend /var/lib/dpkg/lock /var/lib/apt/lists/lock /var/cache/apt/archives/lock >/dev/null 2>&1
  else
    pgrep -x 'apt|apt-get|aptitude|dpkg' >/dev/null || pgrep -f '/usr/bin/unattended-upgrade( |$)' >/dev/null
  fi
}
apt_czekaj() {
  apt_zajety || return 0
  echo "   trwa inna instalacja (apt/dpkg, np. automatyczne aktualizacje) - czekam, az sie skonczy (do 10 minut)..."
  local i=0
  while apt_zajety; do
    i=$((i+1)); [ "$i" -gt 60 ] && return 1
    sleep 10
  done
  echo "   inna instalacja zakonczona - kontynuuje"
}

case "$pm" in
# ------------------------------------------------ APT ---
apt)
  if ! apt_czekaj; then
    echo "UWAGA: inna instalacja (apt/dpkg) nadal trwa - poczekaj, az sie skonczy, i uruchom skrypt ponownie"; exit 1
  fi
  echo
  echo "-> Odswiezanie list pakietow (apt-get update)"
  sudo LC_ALL=C apt-get update 2>&1 | tee "$tmp" | grep -E '^(Err|W:|E:)' | sed 's/^/   /'
  if grep -qiE 'Hash Sum mismatch|Clearsigned file isn.t valid|File has unexpected size|Splitting up .* into data and signature failed|Could not open file /var/lib/apt/lists' "$tmp"; then
    echo "   Listy pakietow sa uszkodzone."
    if pytaj "   Usunac je i pobrac od nowa?"; then
      sudo rm -rf /var/lib/apt/lists/* && sudo mkdir -p /var/lib/apt/lists/partial && sudo apt-get clean
      sudo LC_ALL=C apt-get update 2>&1 | tee "$tmp" | grep -E '^(Err|W:|E:)' | sed 's/^/   /'
    fi
  fi
  grep -qi 'is not valid yet' "$tmp" && echo "   UWAGA: 'not valid yet' - zegar systemowy jest cofniety, ustaw poprawna date"
  klucze=$(grep -oE 'NO_PUBKEY [0-9A-F]+|EXPKEYSIG [0-9A-F]+' "$tmp" | sort -u)
  [ -n "$klucze" ] && echo "   Brak lub wygasly klucz podpisu: $(echo $klucze | tr '\n' ' ') - zainstaluj aktualny klucz od dostawcy repozytorium"
  # Repozytoria z bledami: adresy z linii Err i ostrzezen o braku pliku Release / podpisu
  zle=$(grep -E "^Err|does not have a Release file|NO_PUBKEY|EXPKEYSIG|404" "$tmp" | grep -oE 'https?://[^ ]+' | sed -E 's#(https?://[^/]+(/[^ ]*)?)/(dists|pool)/.*#\1#; s#/$##' | sort -u)
  for url in $zle; do
    case "$url" in *ubuntu.com*|*debian.org*|*linuxmint.com*|*pop-os.org*|*elementary.io*) continue ;; esac
    pliki=$(grep -rlF "$url" /etc/apt/sources.list /etc/apt/sources.list.d/ 2>/dev/null)
    [ -n "$pliki" ] || continue
    echo
    echo "   Niedzialajace repozytorium zewnetrzne: $url"
    echo "   plik: $pliki"
    if pytaj "   Wylaczyc je (plik dostanie koncowke .wylaczone)?"; then
      for f in $pliki; do
        [ "$f" = /etc/apt/sources.list ] && { sudo sed -i "\\#$url#s/^deb/# deb/" "$f"; continue; }
        sudo mv "$f" "$f.wylaczone" && echo "   wylaczone: $f"
      done
    fi
  done
  echo
  echo "-> Ponowne odswiezenie"
  wynik=$(sudo LC_ALL=C apt-get update -qq 2>&1 | grep -E '^(W:|E:)')
  if [ -n "$wynik" ]; then printf '%s\n' "$wynik" | sed 's/^/   /'; fi
  if printf '%s' "$wynik" | grep -q '^E:'; then bledy=$((bledy+1)); else echo "   OK"; fi
  ;;
# ------------------------------------------------ DNF ---
dnf)
  echo
  echo "-> Czyszczenie i przebudowa cache (dnf clean all, makecache)"
  sudo dnf clean all >/dev/null 2>&1
  sudo LC_ALL=C dnf makecache 2>&1 | tee "$tmp" | grep -iE 'error|fail|curl' | sed 's/^/   /'
  zle=$(grep -oE "for repo '[^']+'|repo '[^']+'" "$tmp" | grep -oE "'[^']+'" | tr -d "'" | sort -u)
  for r in $zle; do
    case "$r" in fedora|updates|fedora-cisco-openh264|baseos|appstream|extras) continue ;; esac
    echo
    echo "   Niedzialajace repozytorium: $r"
    if pytaj "   Wylaczyc je?"; then
      sudo dnf config-manager --set-disabled "$r" >/dev/null 2>&1 || sudo dnf config-manager setopt "$r.enabled=0" >/dev/null 2>&1 || echo "   BLAD: nie udalo sie wylaczyc $r"
    fi
  done
  grep -qi 'GPG' "$tmp" && echo "   UWAGA: problem z kluczem GPG repozytorium - zaimportuj aktualny klucz od dostawcy"
  echo
  echo "-> Ponowna przebudowa cache"
  if sudo dnf -q makecache >/dev/null 2>&1; then echo "   OK"; else echo "   nadal bledy (patrz wyzej)"; bledy=$((bledy+1)); fi
  ;;
# ------------------------------------------------ PACMAN ---
pacman)
  [ -e /var/lib/pacman/db.lck ] && ! pgrep -x pacman >/dev/null && pytaj "   Zostala blokada po przerwanym pacmanie. Usunac?" && sudo rm -f /var/lib/pacman/db.lck
  case "${ID:-}" in
    manjaro) ring="manjaro-keyring archlinux-keyring" ;;
    endeavouros) ring="endeavouros-keyring archlinux-keyring" ;;
    *) ring="archlinux-keyring" ;;
  esac
  echo
  echo "-> Mirrory"
  if [ "${ID:-}" = manjaro ] && command -v pacman-mirrors >/dev/null; then
    pytaj "   Wybrac najszybsze mirrory (pacman-mirrors --fasttrack)?" && sudo pacman-mirrors --fasttrack 10
  elif [ "${ID:-}" = arch ] || [ "${ID:-}" = endeavouros ]; then
    if wymagaj reflector "wybieranie dzialajacych mirrorow"; then
      if pytaj "   Wybrac 10 najszybszych aktualnych mirrorow HTTPS (kopia: /etc/pacman.d/mirrorlist.bak)?"; then
        sudo cp /etc/pacman.d/mirrorlist /etc/pacman.d/mirrorlist.bak
        sudo reflector --latest 30 --protocol https --sort rate --number 10 --save /etc/pacman.d/mirrorlist && echo "   zapisano" || { sudo cp /etc/pacman.d/mirrorlist.bak /etc/pacman.d/mirrorlist; echo "   BLAD: reflector - przywrocono poprzednia liste"; }
      fi
    fi
  fi
  echo
  echo "-> Odswiezenie baz i kluczy ($ring)"
  # shellcheck disable=SC2086
  sudo LC_ALL=C pacman -Syy --needed --noconfirm $ring 2>&1 | tee "$tmp" | grep -iE 'error|warning|invalid|corrupt' | sed 's/^/   /'
  if grep -qiE 'signature .* (is unknown trust|is invalid)|invalid or corrupted package|key .* could not be looked up' "$tmp"; then
    echo "   Problem z kluczami podpisow."
    if pytaj "   Odbudowac klucze pacmana od zera (pacman-key --init --populate, 1-2 minuty)?"; then
      sudo rm -rf /etc/pacman.d/gnupg && sudo pacman-key --init && sudo pacman-key --populate && echo "   klucze odbudowane"
      # shellcheck disable=SC2086
      sudo pacman -Sy --needed --noconfirm $ring || bledy=$((bledy+1))
    fi
  fi
  ;;
# ------------------------------------------------ ZYPPER ---
zypper)
  echo
  echo "-> Czyszczenie i odswiezenie repozytoriow (zypper clean, refresh -f)"
  sudo zypper --non-interactive clean -a >/dev/null 2>&1
  sudo LC_ALL=C zypper --non-interactive refresh -f 2>&1 | tee "$tmp" | grep -iE 'error|problem|abort|valid' | sed 's/^/   /'
  zle=$(grep -oE "Repository '[^']+' is invalid|Problem retrieving files from '[^']+'" "$tmp" | grep -oE "'[^']+'" | tr -d "'" | sort -u)
  for r in $zle; do
    alias=$(zypper lr 2>/dev/null | awk -F'|' -v n="$r" '{ gsub(/^ +| +$/, "", $2); gsub(/^ +| +$/, "", $3) } $3 == n || $2 == n { print $2; exit }')
    [ -n "$alias" ] || continue
    pytaj "   Repozytorium '$r' nie dziala. Wylaczyc je?" && sudo zypper modifyrepo -d "$alias"
  done
  sudo zypper --non-interactive refresh >/dev/null 2>&1 && echo "   OK" || bledy=$((bledy+1))
  ;;
apk)
  echo; echo "-> apk update"; sudo apk update || bledy=$((bledy+1)) ;;
ostree)
  echo
  echo "-> rpm-ostree: czyszczenie metadanych i odswiezenie"
  sudo rpm-ostree cleanup -m && sudo rpm-ostree refresh-md && echo "   OK" || bledy=$((bledy+1))
  ;;
*) echo "BLAD: nieznany menedzer pakietow"; bledy=1 ;;
esac

if command -v flatpak >/dev/null; then
  echo
  echo "-> Flatpak: odswiezenie metadanych"
  flatpak update --appstream >/dev/null 2>&1 && echo "   OK" || echo "   bledy - napraw: naprawa-centrum-oprogramowania-linux.txt"
fi

echo
if [ "$bledy" -eq 0 ]; then
  echo "== Gotowe: repozytoria dzialaja =="
  echo "Zainstaluj aktualizacje skryptem aktualizacja-linux.txt."
else
  echo "== Zakonczono z bledami: $bledy (patrz komunikaty powyzej) =="
fi
