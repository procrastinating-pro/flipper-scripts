#!/bin/bash
# Naprawa systemu Linux:
#   1. przerwane i uszkodzone operacje menedzera pakietow (dpkg/apt, dnf, pacman, zypper)
#   2. integralnosc plikow z pakietow (debsums / rpm -V / pacman -Qkk) i ponowna
#      instalacja zmienionych pakietow - po potwierdzeniu
#   3. system plikow (bledy w dzienniku, btrfs scrub po potwierdzeniu) i SMART
#   4. uslugi systemd, ktore sie nie uruchomily; Flatpak
# Brakujace narzedzia (debsums, smartmontools) instaluje po potwierdzeniu.
# Prosi o haslo sudo.
set -u
export PATH="$PATH:/usr/local/sbin:/usr/sbin:/sbin"
[ -r /etc/os-release ] && . /etc/os-release
echo "== Naprawa: ${PRETTY_NAME:-Linux} =="
bledy=0
uwagi=0

krok() { echo; echo "-> $*"; }
blad() { echo "BLAD: $*"; bledy=$((bledy+1)); }
uwaga() { echo "UWAGA: $*"; uwagi=$((uwagi+1)); }
pytaj() {
  printf '%s [t/N]: ' "$1"
  read -r odp || return 1
  case "$odp" in [tTyY]*) return 0 ;; esac
  return 1
}

# --- menedzer pakietow i instalowanie brakujacych narzedzi ---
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

echo "Haslo: wpisz haslo swojego konta (sudo)"
sudo -v || { echo "BLAD: bez sudo naprawa nie jest mozliwa"; exit 1; }

# Wolne miejsce - pelny dysk to czesta przyczyna "zepsutego" systemu
uzycie=$(df -P / | awk 'NR == 2 { sub(/%/, "", $5); print $5 }')
if [ "${uzycie:-0}" -ge 95 ]; then
  uwaga "dysk systemowy zapelniony w ${uzycie}% - najpierw zwolnij miejsce (sprzatanie-linux.txt)"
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

# ------------------------------------------------ 1. MENEDZER PAKIETOW ---
krok "Menedzer pakietow ($pm)"
case "$pm" in
  apt)
    if ! apt_czekaj; then
      uwaga "inna instalacja (apt/dpkg) nadal trwa - poczekaj, az sie skonczy, i uruchom skrypt ponownie"
    else
      echo "   dokanczanie przerwanych instalacji (dpkg --configure -a)"
      sudo dpkg --configure -a || blad "dpkg --configure -a"
      echo "   naprawa zaleznosci (apt-get -f install)"
      sudo apt-get -f install -y || blad "apt-get -f install"
      audyt=$(sudo dpkg --audit 2>&1)
      if [ -n "$audyt" ]; then printf '%s\n' "$audyt" | head -20; uwaga "dpkg --audit zglasza problemy (powyzej)"; else echo "   dpkg --audit: OK"; fi
    fi
    ;;
  dnf)
    echo "   dnf check (zaleznosci, duplikaty)"
    wynik=$(sudo dnf -q check 2>&1)
    if [ -n "$wynik" ]; then printf '%s\n' "$wynik" | head -20; uwaga "dnf check zglasza problemy (powyzej)"; else echo "   OK"; fi
    ;;
  pacman)
    if [ -e /var/lib/pacman/db.lck ]; then
      if pgrep -x pacman >/dev/null; then
        uwaga "pacman wlasnie dziala - poczekaj i uruchom skrypt ponownie"
      elif pytaj "   Zostala blokada po przerwanym pacmanie (/var/lib/pacman/db.lck). Usunac?"; then
        sudo rm -f /var/lib/pacman/db.lck && echo "   blokada usunieta"
      fi
    fi
    echo "   spojnosc bazy pakietow (pacman -Dk)"
    sudo pacman -Dk || uwaga "pacman -Dk zglasza problemy (powyzej)"
    ;;
  zypper)
    echo "   zypper verify (zaleznosci)"
    sudo zypper --non-interactive verify || uwaga "zypper verify zglasza problemy (powyzej)"
    ;;
  ostree)
    echo "   system niezmienny - stan wdrozen:"
    rpm-ostree status | head -25
    echo "   Gdy ostatnia aktualizacja zepsula system: sudo rpm-ostree rollback i restart."
    ;;
  *) echo "   nieznany menedzer pakietow - pomijam" ;;
esac

# ------------------------------------------------ 2. INTEGRALNOSC PLIKOW ---
krok "Integralnosc plikow z pakietow (kilka minut)"
zmienione=""
case "$pm" in
  apt)
    if wymagaj debsums "sprawdzanie plikow pakietow"; then
      # -c: tylko zmienione pliki (bez plikow konfiguracyjnych); debsums zwraca nazwy plikow
      pliki=$(sudo debsums -c 2>/dev/null)
      if [ -n "$pliki" ]; then
        zmienione=$(printf '%s\n' "$pliki" | xargs -r dpkg -S 2>/dev/null | grep -v '^diversion' | cut -d: -f1 | tr ',' '\n' | awk '{$1=$1; print}' | sort -u)
      fi
    fi
    ;;
  dnf|zypper)
    # rpm -Va: linie z '5' (inna suma) dla plikow innych niz konfiguracyjne ('c')
    pliki=$(sudo rpm -Va --nomtime --nosize --nouser --nogroup --nomode --nordev 2>/dev/null | awk '$1 ~ /5/ && $2 != "c" { print $NF }')
    if [ -n "$pliki" ]; then zmienione=$(printf '%s\n' "$pliki" | xargs -r rpm -qf --qf '%{NAME}\n' 2>/dev/null | sort -u); fi
    ;;
  pacman)
    zmienione=$(sudo LC_ALL=C pacman -Qkk 2>&1 | grep -iE 'checksum mismatch' | grep -v '/etc/' | sed -E 's/^warning: ([^:]+):.*/\1/' | sort -u)
    ;;
  *) echo "   pomijam" ;;
esac
if [ -n "$zmienione" ]; then
  n=$(printf '%s\n' "$zmienione" | wc -l)
  echo "   pakiety ze zmienionymi lub uszkodzonymi plikami: $n"
  printf '%s\n' "$zmienione" | head -30 | sed 's/^/     /'
  if pytaj "   Zainstalowac je ponownie (przywraca oryginalne pliki)?"; then
    # shellcheck disable=SC2086
    case "$pm" in
      apt) sudo apt-get install -y --reinstall $zmienione || blad "apt-get --reinstall" ;;
      dnf) sudo dnf reinstall -y $zmienione || blad "dnf reinstall" ;;
      zypper) sudo zypper --non-interactive install -f $zmienione || blad "zypper install -f" ;;
      pacman) sudo pacman -S --noconfirm $zmienione || blad "pacman -S" ;;
    esac
  else
    uwaga "pakiety ze zmienionymi plikami nie zostaly naprawione"
  fi
elif [ "$pm" = apt ] && ! command -v debsums >/dev/null; then
  echo "   pominieto (brak debsums)"
else
  echo "   OK - pliki zgodne z pakietami"
fi

# ------------------------------------------------ 3. DYSK ---
krok "System plikow"
root_dev=$(findmnt -n -o SOURCE / | sed 's/\[.*\]//')
root_fs=$(findmnt -n -o FSTYPE /)
echo "   / : $root_dev ($root_fs)"
bledy_fs=$(sudo journalctl -k -b --no-pager 2>/dev/null | grep -iE 'EXT4-fs error|BTRFS (error|critical)|XFS.*(corrupt|error)|I/O error' | tail -5)
if [ -n "$bledy_fs" ]; then
  printf '%s\n' "$bledy_fs" | sed 's/^/     /'
  uwaga "bledy systemu plikow lub dysku w dzienniku jadra (powyzej)"
else
  echo "   brak bledow systemu plikow w dzienniku od uruchomienia"
fi
case "$root_fs" in
  ext4|ext3|ext2)
    stan=$(sudo LC_ALL=C tune2fs -l "$root_dev" 2>/dev/null | awk -F: '/^Filesystem state/ { gsub(/^ +/, "", $2); print $2 }')
    echo "   stan ext4: ${stan:-nieznany}"
    if [ -n "$bledy_fs" ] || { [ -n "$stan" ] && [ "$stan" != "clean" ]; }; then
      echo "   Dysku systemowego ext4 nie da sie sprawdzic w trakcie pracy. Pelne sprawdzenie przy starcie:"
      echo "   w menu GRUB nacisnij 'e', dopisz do linii 'linux' parametr fsck.mode=force i uruchom (Ctrl+X)."
    fi
    ;;
  btrfs)
    sudo btrfs device stats / 2>/dev/null | awk '$2 != 0' | sed 's/^/     /'
    if pytaj "   Sprawdzic sumy kontrolne wszystkich danych (btrfs scrub, w tle mozna pracowac, kilka-kilkadziesiat minut)?"; then
      sudo btrfs scrub start -B / || blad "btrfs scrub"
    fi
    ;;
esac

krok "Stan dyskow (SMART)"
if wymagaj smartctl "odczyt stanu dyskow SMART" apt=smartmontools dnf=smartmontools pacman=smartmontools zypper=smartmontools apk=smartmontools; then
  for d in $(lsblk -dno NAME,TYPE | awk '$2 == "disk" && $1 !~ /^(loop|zram|ram)/ { print $1 }'); do
    wynik=$(sudo LC_ALL=C smartctl -H "/dev/$d" 2>/dev/null | grep -iE 'overall-health|SMART Health Status|result')
    if [ -z "$wynik" ]; then echo "   /dev/$d: brak danych SMART"
    elif printf '%s' "$wynik" | grep -qiE 'PASSED|OK'; then echo "   /dev/$d: OK"
    else echo "   /dev/$d: $wynik"; uwaga "/dev/$d - SMART zglasza problem: zrob kopie danych"
    fi
  done
else
  echo "   pominieto (brak smartmontools)"
fi

# ------------------------------------------------ 4. USLUGI, FLATPAK ---
krok "Uslugi systemd, ktore sie nie uruchomily"
if command -v systemctl >/dev/null; then
  nieudane=$(systemctl --failed --no-legend --plain 2>/dev/null | awk '{ print $1 }')
  if [ -n "$nieudane" ]; then
    for u in $nieudane; do echo "   $u"; sudo journalctl -u "$u" -b -n 3 --no-pager -o cat 2>/dev/null | sed 's/^/       /'; done
    uwaga "nieudane uslugi (powyzej) - sprawdz: systemctl status NAZWA"
    if pytaj "   Sprobowac uruchomic je ponownie?"; then
      for u in $nieudane; do sudo systemctl restart "$u" && echo "   $u: dziala" || echo "   $u: nadal nie dziala"; done
    fi
  else
    echo "   OK"
  fi
fi

if command -v flatpak >/dev/null; then
  krok "Flatpak (flatpak repair)"
  sudo flatpak repair || blad "flatpak repair (systemowy)"
  flatpak repair --user >/dev/null 2>&1
fi

# ------------------------------------------------ PODSUMOWANIE ---
echo
restart=0
[ -f /var/run/reboot-required ] && restart=1
if [ "$bledy" -eq 0 ] && [ "$uwagi" -eq 0 ]; then
  echo "== Gotowe: nie znaleziono problemow =="
elif [ "$bledy" -eq 0 ]; then
  echo "== Gotowe, uwagi: $uwagi (patrz wyzej) =="
else
  echo "== Zakonczono: bledy $bledy, uwagi $uwagi =="
fi
if [ "$restart" -eq 1 ]; then
  echo "UWAGA: wymagany restart systemu"
  if pytaj "Uruchomic ponownie teraz?"; then sudo systemctl reboot; fi
fi
