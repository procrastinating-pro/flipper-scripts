#!/bin/bash
# Raporty o komputerze z Linuxem do pliku:
#   system, sprzet (inxi, lspci, lsusb), dyski i SMART, temperatury, pakiety,
#   uslugi i procesy, siec, historia aktualizacji, bledy z dziennikow (biezace
#   i poprzednie uruchomienie), awarie programow (coredump).
# Wszystko trafia do folderu Raport-<komputer>-<data> (pulpit albo katalog
# domowy) i do archiwum .tar.gz obok. Niczego nie zmienia i niczego nie wysyla.
# Brakujace narzedzia (inxi, smartmontools, lm-sensors) instaluje po
# potwierdzeniu. Haslo sudo jest opcjonalne - bez niego czesc raportow pomija.
set -u
export PATH="$PATH:/usr/local/sbin:/usr/sbin:/sbin"
[ -r /etc/os-release ] && . /etc/os-release
echo "== Raporty: ${PRETTY_NAME:-Linux} =="
t0=$(date +%s)
host=$(hostname 2>/dev/null || cat /etc/hostname)
pulpit=$(xdg-user-dir DESKTOP 2>/dev/null)
{ [ -n "$pulpit" ] && [ -d "$pulpit" ] && [ "$pulpit" != "$HOME" ]; } || pulpit=$HOME
nazwa="Raport-$host-$(date +%Y%m%d-%H%M)"
dir="$pulpit/$nazwa"
mkdir -p "$dir" || { echo "BLAD: nie udalo sie utworzyc $dir"; exit 1; }
echo "Folder: $dir"
spis="$dir/00-spis.txt"
bledy=0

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
    *) echo "   zainstaluj recznie: $*"; return 1 ;;
  esac
}

# --- brakujace narzedzia: jedno pytanie o wszystkie ---
brak=""
command -v inxi >/dev/null || brak="$brak inxi"
command -v smartctl >/dev/null || brak="$brak smartmontools"
command -v sensors >/dev/null || { [ "$pm" = pacman ] && brak="$brak lm_sensors" || brak="$brak lm-sensors"; }
[ "$pm" = dnf ] && brak=${brak/lm-sensors/lm_sensors}
[ "$pm" = zypper ] && brak=${brak/lm-sensors/sensors}
brak=${brak# }
if [ -n "$brak" ] && [ "$pm" != ostree ]; then
  echo
  echo "Brakuje narzedzi, ktore daja pelniejszy raport: $brak"
  echo "  inxi - podsumowanie sprzetu, smartmontools - stan dyskow, lm-sensors - temperatury"
  # shellcheck disable=SC2086
  if pytaj "Zainstalowac je?"; then zainstaluj $brak || echo "   nie udalo sie zainstalowac - raport bedzie bez nich"; fi
fi

echo
echo "Czesc raportow (SMART, dmesg, pelne dzienniki) wymaga hasla sudo."
sudo_ok=0
if pytaj "Podac haslo sudo?"; then sudo -v && sudo_ok=1; fi

# raport PLIK "OPIS" [-s] KOMENDA... - wynik komendy do pliku; -s = wymaga sudo
raport() {
  local plik=$1 opis=$2 s
  shift 2
  if [ "${1:-}" = "-s" ]; then
    shift
    if [ "$sudo_ok" -ne 1 ]; then
      printf '   %-44s pominiete (sudo)\n' "$opis"
      printf '%-30s %s - pominiete, wymaga sudo\n' "$plik" "$opis" >> "$spis.tmp"
      return
    fi
  fi
  printf '   %-44s ' "$opis"
  s=$(date +%s)
  if "$@" > "$dir/$plik" 2>&1; then
    echo "OK ($(( $(date +%s) - s )) s)"
    printf '%-30s %s\n' "$plik" "$opis" >> "$spis.tmp"
  else
    echo "czesciowo (patrz plik)"
    printf '%-30s %s - z bledami (patrz plik)\n' "$plik" "$opis" >> "$spis.tmp"
    bledy=$((bledy+1))
  fi
}
naglowek() { echo; printf '%.0s=' $(seq 78); echo; echo "$*"; printf '%.0s=' $(seq 78); echo; }
# uruchom KOMENDA... - z naglowkiem; pomija brakujace programy
uruchom() {
  naglowek "$*"
  if [ "$1" = sudo ] || command -v "$1" >/dev/null 2>&1; then "$@" 2>&1; else echo "(brak programu $1)"; fi
  return 0
}

r_system() {
  echo "Raport utworzony: $(date '+%Y-%m-%d %H:%M')"
  uruchom cat /etc/os-release
  uruchom uname -a
  uruchom uptime
  uruchom hostnamectl
  naglowek "Sesja graficzna"
  echo "XDG_SESSION_TYPE=${XDG_SESSION_TYPE:-} XDG_CURRENT_DESKTOP=${XDG_CURRENT_DESKTOP:-}"
  [ -r /proc/cmdline ] && { naglowek "Parametry jadra"; cat /proc/cmdline; }
  return 0
}
r_sprzet() {
  # -z ukrywa dane osobowe (numery seryjne, adresy MAC, IP)
  command -v inxi >/dev/null && uruchom inxi -Fxxz -c0
  uruchom lscpu
  uruchom free -h
  uruchom lspci -nnk
  uruchom lsusb
  if [ "$sudo_ok" -eq 1 ] && command -v dmidecode >/dev/null; then
    naglowek "Plyta glowna i BIOS (dmidecode, bez numerow seryjnych)"
    for k in system-manufacturer system-product-name baseboard-manufacturer baseboard-product-name bios-vendor bios-version bios-release-date; do
      printf '%-24s %s\n' "$k" "$(sudo dmidecode -s "$k" 2>/dev/null)"
    done
  fi
  command -v sensors >/dev/null && uruchom sensors
  return 0
}
r_dyski() {
  uruchom lsblk -e 7 -o NAME,SIZE,TYPE,FSTYPE,MOUNTPOINTS,MODEL,ROTA,TRAN
  uruchom df -hT -x tmpfs -x devtmpfs -x squashfs -x overlay
  uruchom findmnt --real
  if command -v smartctl >/dev/null && [ "$sudo_ok" -eq 1 ]; then
    for d in $(lsblk -dno NAME,TYPE | awk '$2 == "disk" && $1 !~ /^(loop|zram|ram)/ { print $1 }'); do
      naglowek "SMART /dev/$d"
      sudo smartctl -a "/dev/$d" 2>&1 | grep -vE '^(Serial Number|LU WWN Device Id|Namespace 1 IEEE EUI-64):'
    done
  fi
  command -v btrfs >/dev/null && findmnt -n -t btrfs / >/dev/null && [ "$sudo_ok" -eq 1 ] && uruchom sudo btrfs device stats /
  return 0
}
r_pakiety() {
  case "$pm" in
    apt) uruchom dpkg-query -W -f '${Package}\t${Version}\t${Status}\n' ;;
    dnf|zypper|ostree) uruchom rpm -qa --qf '%{NAME}\t%{VERSION}-%{RELEASE}\t%{ARCH}\n' ;;
    pacman) uruchom pacman -Q ;;
    apk) uruchom apk info -v ;;
  esac
  command -v flatpak >/dev/null && uruchom flatpak list --columns=application,version,origin,installation
  command -v snap >/dev/null && uruchom snap list
  [ "$pm" = ostree ] && uruchom rpm-ostree status
  return 0
}
r_aktualizacje() {
  case "$pm" in
    apt) naglowek "/var/log/apt/history.log (ostatnie 300 linii)"; tail -n 300 /var/log/apt/history.log 2>&1 ;;
    dnf) uruchom dnf history list ;;
    pacman) naglowek "/var/log/pacman.log (ostatnie 300 linii)"; tail -n 300 /var/log/pacman.log 2>&1 ;;
    zypper) naglowek "/var/log/zypp/history (ostatnie 300 linii)"; sudo -n tail -n 300 /var/log/zypp/history 2>&1 ;;
    ostree) uruchom rpm-ostree status -v ;;
  esac
  [ -f /var/run/reboot-required ] && { naglowek "Wymagany restart"; cat /var/run/reboot-required.pkgs 2>/dev/null; }
  return 0
}
r_uslugi() {
  uruchom systemctl --failed
  uruchom systemd-analyze
  naglowek "systemd-analyze blame (30 najwolniejszych)"; systemd-analyze blame 2>&1 | head -30
  naglowek "Procesy - 30 najwiekszych (pamiec)"; ps -eo pid,user,%cpu,%mem,rss,etime,comm --sort=-%mem | head -31
  naglowek "Autostart uzytkownika (~/.config/autostart)"; ls -la "$HOME/.config/autostart" 2>&1
  uruchom systemctl --user list-unit-files --state=enabled
  return 0
}
r_siec() {
  uruchom ip -br addr
  uruchom ip addr
  uruchom ip route
  uruchom ip -6 route
  command -v resolvectl >/dev/null && uruchom resolvectl status
  naglowek "/etc/resolv.conf"; cat /etc/resolv.conf 2>&1
  naglowek "/etc/hosts"; cat /etc/hosts 2>&1
  command -v nmcli >/dev/null && { uruchom nmcli general status; uruchom nmcli device status; uruchom nmcli connection show; }
  command -v rfkill >/dev/null && uruchom rfkill list
  command -v ss >/dev/null && uruchom ss -tulpn
  return 0
}
r_bledy() {
  naglowek "Bledy z biezacego uruchomienia (journalctl -p err -b)"
  journalctl -p err -b --no-pager 2>&1 | tail -n 2000
  naglowek "Bledy z poprzedniego uruchomienia (journalctl -p err -b -1)"
  journalctl -p err -b -1 --no-pager 2>&1 | tail -n 1000
  naglowek "Ostatnie uruchomienia (journalctl --list-boots)"
  journalctl --list-boots --no-pager 2>&1 | tail -n 15
  return 0
}
r_jadro() {
  naglowek "dmesg - bledy i ostrzezenia"
  sudo dmesg --level=emerg,alert,crit,err,warn -T 2>&1 | tail -n 1500
  naglowek "Bledy sprzetowe (MCE, AER, I/O, firmware)"
  sudo dmesg -T 2>&1 | grep -iE 'mce|machine check|aer|i/o error|firmware.*(fail|error)|segfault' | tail -n 200
  return 0
}
r_awarie() {
  if command -v coredumpctl >/dev/null; then
    naglowek "Awarie programow (coredumpctl list, 30 dni)"
    coredumpctl list --no-pager --since=-30d 2>&1 | tail -n 50
  fi
  [ -d /var/crash ] && { naglowek "/var/crash"; ls -la /var/crash 2>&1; }
  return 0
}

echo
echo "-> Zbieranie raportow (zwykle 1-3 minuty)"
: > "$spis.tmp"
raport 01-system.txt "System" r_system
raport 02-sprzet.txt "Sprzet (inxi, lscpu, lspci, lsusb, sensors)" r_sprzet
raport 03-dyski.txt "Dyski, woluminy, SMART" r_dyski
raport 04-pakiety.txt "Zainstalowane pakiety" r_pakiety
raport 05-aktualizacje.txt "Historia aktualizacji" r_aktualizacje
raport 06-uslugi-procesy.txt "Uslugi, start systemu, procesy" r_uslugi
raport 07-siec.txt "Siec" r_siec
raport 08-bledy-dziennik.txt "Bledy z dziennika systemd" r_bledy
raport 09-jadro.txt "Log jadra (dmesg)" -s r_jadro
raport 10-awarie.txt "Awarie programow (coredump)" r_awarie

{
  echo "Raport komputera $host - $(date '+%Y-%m-%d %H:%M')"
  echo "System: ${PRETTY_NAME:-Linux}"
  echo "sudo: $([ "$sudo_ok" -eq 1 ] && echo tak || echo nie)"
  echo
  echo "UWAGA: raport zawiera dane o tym komputerze i uzytkowniku (nazwy, adresy sieciowe,"
  echo "zainstalowane programy, dzienniki systemowe). Wysylaj go tylko osobie, ktorej ufasz."
  echo
  echo "Plik                           Zawartosc"
  printf '%.0s-' $(seq 78); echo
  cat "$spis.tmp"
} > "$spis"
rm -f "$spis.tmp"

echo
echo "-> Pakowanie"
if tar -czf "$dir.tar.gz" -C "$pulpit" "$nazwa" 2>/dev/null; then
  echo "   $dir.tar.gz ($(du -h "$dir.tar.gz" | cut -f1))"
else
  echo "BLAD: nie udalo sie spakowac - wyslij caly folder"
  bledy=$((bledy+1))
fi

echo
echo "UWAGA: raport zawiera dane o komputerze i uzytkowniku (adresy sieciowe, programy, dzienniki)."
echo "       Wysylaj go tylko osobie, ktorej ufasz."
echo "Czas: $(( $(date +%s) - t0 )) s"
if [ "$bledy" -eq 0 ]; then echo "== Gotowe: raport zapisany =="; else echo "== Gotowe, czesc raportow z bledami: $bledy (patrz 00-spis.txt) =="; fi
command -v xdg-open >/dev/null && [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ] && xdg-open "$pulpit" >/dev/null 2>&1 &
exit 0
