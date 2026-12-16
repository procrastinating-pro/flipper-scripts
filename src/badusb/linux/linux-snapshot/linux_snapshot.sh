#!/bin/bash
# Migawka systemu Linux przed zmianami (odpowiednik punktu przywracania):
#   Snapper (openSUSE, czesto Btrfs), Timeshift (Ubuntu, Mint, Fedora, Arch...)
#   albo przypiecie biezacego wdrozenia w systemach rpm-ostree (Silverblue,
#   Kinoite). Gdy nie ma zadnego narzedzia, proponuje instalacje Timeshift.
#   Sprawdza, ze migawka powstala, i pokazuje ostatnie migawki.
# Prosi o haslo sudo.
set -u
export PATH="$PATH:/usr/local/sbin:/usr/sbin:/sbin"
[ -r /etc/os-release ] && . /etc/os-release
echo "== Migawka systemu: ${PRETTY_NAME:-Linux} =="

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
    *) echo "   zainstaluj recznie: $*"; return 1 ;;
  esac
}
koniec() { echo; echo "$1"; exit "${2:-0}"; }

echo "Haslo: wpisz haslo swojego konta (sudo)"
sudo -v || koniec "BLAD: bez sudo nie da sie utworzyc migawki" 1

root_fs=$(findmnt -n -o FSTYPE /)
wolne=$(df -Pk / | awk 'NR == 2 { print int($4 / 1024 / 1024) }')
echo "System plikow /: $root_fs, wolne: ${wolne} GB"
[ "${wolne:-0}" -lt 5 ] && echo "UWAGA: malo wolnego miejsca - migawka moze sie nie utworzyc"

domyslny="Migawka reczna $(date '+%Y-%m-%d %H:%M')"
opis() {
  echo
  printf "Opis migawki (Enter = '%s'): " "$domyslny"
  read -r o || o=""
  [ -n "$o" ] || o=$domyslny
}

# ------------------------------------------------ RPM-OSTREE ---
if [ "$pm" = ostree ]; then
  echo
  echo "System niezmienny (rpm-ostree): kazda aktualizacja tworzy nowe wdrozenie, a poprzednie"
  echo "zostaje do wyboru w menu startowym. Przypiecie chroni biezace wdrozenie przed usunieciem."
  rpm-ostree status | head -30
  if pytaj "Przypiac biezace wdrozenie (ostree admin pin 0)?"; then
    sudo ostree admin pin 0 || koniec "BLAD: ostree admin pin" 1
    echo "Przypiete. Powrot: wybierz je w menu startowym albo: sudo rpm-ostree rollback"
    echo "Odpiecie, gdy nie bedzie potrzebne: sudo ostree admin pin --unpin 0"
  fi
  koniec "== Gotowe =="
fi

# ------------------------------------------------ SNAPPER ---
if command -v snapper >/dev/null && sudo snapper list-configs 2>/dev/null | grep -qE '^root[[:space:]]|[[:space:]]root[[:space:]]'; then
  echo
  echo "Narzedzie: Snapper (konfiguracja root)"
  opis
  przed=$(sudo snapper -c root list --columns number 2>/dev/null | grep -cE '^[[:space:]]*[0-9]+')
  nr=$(sudo snapper -c root create --description "$o" --cleanup-algorithm number --print-number) || koniec "BLAD: snapper create" 1
  echo
  echo "Utworzono migawke nr $nr."
  echo "Ostatnie migawki:"
  sudo snapper -c root list 2>/dev/null | tail -n 6 | sed 's/^/   /'
  echo
  echo "Jak przywrocic: w menu GRUB wybierz 'Start bootloader from a read-only snapshot', uruchom"
  echo "migawke, a potem: sudo snapper rollback. Pliki w /home zwykle nie sa objete migawka."
  koniec "== Gotowe: migawka utworzona =="
fi

# ------------------------------------------------ TIMESHIFT ---
if ! command -v timeshift >/dev/null; then
  echo
  echo "Brak narzedzia do migawek systemu."
  echo "Timeshift tworzy migawki plikow systemowych (bez katalogu domowego) - na Btrfs natychmiastowe,"
  echo "na ext4 kopia rsync (pierwsza trwa kilka-kilkanascie minut i zajmuje kilka-kilkanascie GB)."
  [ "$pm" = zypper ] && echo "Na openSUSE zalecany jest Snapper (sudo zypper install snapper; konfiguracja dla Btrfs)."
  [ "$pm" = apk ] && koniec "Alpine: brak pakietu Timeshift - uzyj recznej kopii (np. rsync) albo migawek LVM/Btrfs." 1
  pytaj "Zainstalowac Timeshift?" || koniec "Bez narzedzia do migawek nie da sie jej utworzyc." 1
  zainstaluj timeshift || koniec "BLAD: instalacja Timeshift nie powiodla sie" 1
fi

echo
echo "Narzedzie: Timeshift"
tryb=()
# Konfiguracje sprawdzamy przed pierwszym "timeshift --list": Timeshift przy pierwszym uruchomieniu
# z wiersza polecen sam zapisuje ustawienia - na Ubuntu 24.04 (Timeshift 24.01) z codziennym harmonogramem i katalogiem domowym
# (exclude "+ /home/<uzytkownik>/**"), co na ext4 kopiuje caly /home na dysk systemowy.
cfg=/etc/timeshift/timeshift.json
if ! sudo test -s "$cfg" || sudo grep -qE '"do_first_run"[[:space:]]*:[[:space:]]*"true"|"backup_device_uuid"[[:space:]]*:[[:space:]]*""' "$cfg"; then
  echo "Timeshift nie jest jeszcze skonfigurowany."
  uuid=$(findmnt -n -o UUID /)
  [ -n "$uuid" ] || koniec "BLAD: nie znaleziono UUID systemu plikow / - skonfiguruj Timeshift w programie." 1
  if [ "$root_fs" = btrfs ]; then
    echo "System plikow Btrfs - zostanie uzyty tryb BTRFS (migawki na tym samym dysku, kilka sekund)."
    tryb=(--btrfs); btrfs=true
  else
    echo "Zostanie uzyty tryb RSYNC z kopia na dysku systemowym."
    echo "Lepiej: kopia na innym dysku - skonfiguruj ja w programie Timeshift (Ustawienia > Lokalizacja)."
    tryb=(--rsync); btrfs=false
  fi
  echo "Ustawienia: bez katalogow domowych i /root, bez automatycznego harmonogramu (tylko reczne migawki)."
  pytaj "Zapisac te ustawienia i kontynuowac?" || koniec "Skonfiguruj Timeshift w programie i uruchom skrypt ponownie." 1
  sudo mkdir -p /etc/timeshift
  sudo tee "$cfg" >/dev/null <<EOF || koniec "BLAD: nie udalo sie zapisac $cfg" 1
{
  "backup_device_uuid" : "$uuid",
  "parent_device_uuid" : "",
  "do_first_run" : "false",
  "btrfs_mode" : "$btrfs",
  "include_btrfs_home_for_backup" : "false",
  "include_btrfs_home_for_restore" : "false",
  "stop_cron_emails" : "true",
  "schedule_monthly" : "false",
  "schedule_weekly" : "false",
  "schedule_daily" : "false",
  "schedule_hourly" : "false",
  "schedule_boot" : "false",
  "count_monthly" : "2",
  "count_weekly" : "3",
  "count_daily" : "5",
  "count_hourly" : "6",
  "count_boot" : "5",
  "exclude" : [
    "/root/**",
    "/home/*/**"
  ],
  "exclude-apps" : []
}
EOF
else
  # Istniejace ustawienia: ostrzez, gdy obejmuja katalog domowy (na ext4 to setki GB na dysku systemowym)
  if sudo grep -qE '"\+ /(home|root)/' "$cfg"; then
    echo
    echo "UWAGA: ustawienia Timeshift obejmuja katalog domowy:"
    sudo grep -E '"\+ /(home|root)/' "$cfg" | sed 's/^[[:space:]]*/   /'
    echo "Kazda migawka kopiuje wtedy Twoje pliki na ten sam dysk - to nie jest kopia zapasowa."
    if pytaj "Wylaczyc katalog domowy z migawek?"; then
      sudo sed -i -E 's#"\+ (/(home|root)/[^"]*)"#"\1"#' "$cfg" || koniec "BLAD: nie udalo sie zmienic $cfg" 1
      echo "Katalog domowy wylaczony z migawek."
    fi
  fi
  harm=$(sudo grep -oE '"schedule_(monthly|weekly|daily|hourly|boot)"[[:space:]]*:[[:space:]]*"true"' "$cfg" | sed -E 's/"schedule_([a-z]+)".*/\1/' | tr '\n' ' ')
  if [ -n "$harm" ]; then
    echo
    echo "Timeshift tworzy tez migawki automatycznie: $harm"
    echo "(sprawdzane co godzine; na ext4 kazda taka migawka obciaza dysk)."
    if pytaj "Wylaczyc automatyczne migawki (zostana tylko reczne)?"; then
      sudo sed -i -E 's/("schedule_[a-z]+"[[:space:]]*:[[:space:]]*)"true"/\1"false"/' "$cfg" || koniec "BLAD: nie udalo sie zmienic $cfg" 1
      echo "Automatyczne migawki wylaczone."
    fi
  fi
fi
# Trwajaca migawka (np. automatyczna z harmonogramu) - druga naraz by sie nie udala
if pgrep -x timeshift >/dev/null; then
  echo
  echo "UWAGA: Timeshift juz pracuje (inna migawka w toku):"
  pgrep -a -x timeshift | sed 's/^/   /'
  koniec "Poczekaj, az skonczy, albo zatrzymaj go: sudo pkill -x timeshift" 1
fi
lista=$(sudo timeshift --list 2>&1)
opis
przed=$(printf '%s\n' "$lista" | grep -cE '^[0-9]+[[:space:]]+>')
echo
echo "-> Tworzenie migawki (Btrfs: kilka sekund; rsync: pierwsza kilka-kilkanascie minut)"
[ "$root_fs" != btrfs ] && echo "   (to moze potrwac kilkanascie minut - nie zamykaj okna)"
# Bez --tags: domyslny znacznik to O (na zadanie), a Timeshift 24.01 blednie odrzuca jawne "--tags O".
# Komunikaty na biezaco (bez tail), zeby dluga kopia rsync nie wygladala na zawieszona.
sudo timeshift --create "${tryb[@]}" --comments "$o" --scripted 2>&1 | grep --line-buffered -vE '^[[:space:]]*$' | sed -u 's/^/   /'
lista=$(sudo timeshift --list 2>&1)
po=$(printf '%s\n' "$lista" | grep -cE '^[0-9]+[[:space:]]+>')
echo
if [ "$po" -gt "$przed" ]; then
  echo "Ostatnie migawki:"
  printf '%s\n' "$lista" | grep -E '^[0-9]+[[:space:]]+>' | tail -n 5 | sed 's/^/   /'
  echo
  echo "Jak przywrocic: program Timeshift > wybierz migawke > Przywroc."
  echo "Gdy system nie startuje: uruchom Linuxa z pendrive'a, zainstaluj tam Timeshift i przywroc migawke."
  koniec "== Gotowe: migawka utworzona =="
else
  printf '%s\n' "$lista" | tail -n 10 | sed 's/^/   /'
  koniec "== Nie udalo sie utworzyc migawki - sprawdz komunikaty powyzej ==" 1
fi
