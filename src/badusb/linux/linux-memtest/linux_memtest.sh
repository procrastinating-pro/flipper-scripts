#!/bin/bash
# Test pamieci RAM Linux:
#   moduly RAM, bledy pamieci zgloszone przez jadro (EDAC/ECC, MCE), test
#   w dzialajacym systemie (memtester) albo pelny test przy nastepnym starcie
#   (memtest86+ z menu GRUB) - do wyboru. Brakujace memtester / memtest86+
#   instaluje po potwierdzeniu. Prosi o haslo sudo.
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
echo "== Test pamieci RAM: ${PRETTY_NAME:-Linux} =="

echo "Haslo: wpisz haslo swojego konta (sudo)"
sudo -v || { echo "BLAD: bez sudo test nie jest mozliwy"; exit 1; }

echo
echo "-> Zainstalowana pamiec"
free -h | sed 's/^/   /'
if command -v dmidecode >/dev/null; then
  sudo LC_ALL=C dmidecode -t memory 2>/dev/null | awk -F': ' '
    /^Memory Device/ { if (sz != "" && sz !~ /No Module/) printf "   %-14s %-8s %-6s %s %s\n", loc, sz, typ, sp, man; sz=loc=typ=sp=man="" }
    /^\tSize:/ { sz=$2 } /^\tLocator:/ { loc=$2 } /^\tType:/ { typ=$2 } /^\tConfigured Memory Speed:/ { sp=$2 } /^\tManufacturer:/ { man=$2 }
    END { if (sz != "" && sz !~ /No Module/) printf "   %-14s %-8s %-6s %s %s\n", loc, sz, typ, sp, man }'
fi

echo
echo "-> Bledy pamieci zgloszone przez system"
if [ -d /sys/devices/system/edac/mc ] && ls /sys/devices/system/edac/mc/mc* >/dev/null 2>&1; then
  ce=$(cat /sys/devices/system/edac/mc/mc*/ce_count 2>/dev/null | awk '{ s += $1 } END { print s + 0 }')
  ue=$(cat /sys/devices/system/edac/mc/mc*/ue_count 2>/dev/null | awk '{ s += $1 } END { print s + 0 }')
  echo "   EDAC (pamiec ECC): korygowane $ce, niekorygowane $ue"
  [ "$ue" -gt 0 ] && echo "   UWAGA: niekorygowane bledy pamieci - modul RAM do wymiany"
  [ "$ce" -gt 0 ] && echo "   UWAGA: korygowane bledy pamieci - modul moze sie psuc"
else
  echo "   EDAC niedostepny (zwykla pamiec bez ECC - bledy wykryje tylko test)"
fi
mce=$(sudo journalctl -k -b --no-pager 2>/dev/null | grep -iE 'Hardware Error|mce:.*(memory|DRAM)|EDAC.*(CE|UE) ' | tail -5)
if [ -n "$mce" ]; then printf '%s\n' "$mce" | sed 's/^/   /'; echo "   UWAGA: jadro zglaszalo bledy sprzetowe (powyzej)"
else echo "   brak bledow sprzetowych pamieci w dzienniku od uruchomienia"; fi

# Pozycja memtest w menu GRUB
grubcfg=""
for f in /boot/grub/grub.cfg /boot/grub2/grub.cfg /boot/efi/EFI/*/grub.cfg; do [ -r "$f" ] || sudo test -r "$f" && { grubcfg=$f; break; }; done
memtest_poz() { [ -n "$grubcfg" ] && sudo grep -oiE "^[[:space:]]*menuentry ['\"][^'\"]*memtest[^'\"]*['\"]" "$grubcfg" | head -1 | sed -E "s/^[[:space:]]*menuentry ['\"]//; s/['\"]$//"; }

echo
echo "Rodzaj testu:"
echo "  1 - w dzialajacym systemie (memtester): sprawdza czesc wolnej pamieci, 5-20 minut"
echo "  2 - pelny przy nastepnym starcie (memtest86+ z menu GRUB): cala pamiec, 30 minut - kilka godzin"
echo "  0 - bez testu"
printf 'Wybierz [1]: '
read -r wyb || wyb=0
wyb=${wyb:-1}

case "$wyb" in
1)
  if wymagaj memtester "test pamieci w dzialajacym systemie"; then
    wolna=$(awk '/MemAvailable/ { print int($2 / 1024) }' /proc/meminfo)
    mb=$(( wolna * 6 / 10 )); [ "$mb" -gt 4096 ] && mb=4096; [ "$mb" -lt 256 ] && mb=256
    printf 'Ile MB sprawdzic (wolne: %s MB) [%s]: ' "$wolna" "$mb"
    read -r ile || ile=""
    case "$ile" in ''|*[!0-9]*) ile=$mb ;; esac
    echo
    echo "-> memtester ${ile}M, 1 przebieg (zamknij inne programy; Ctrl+C przerywa)"
    if sudo memtester "${ile}M" 1; then
      echo; echo "== Wynik: brak bledow w sprawdzonych ${ile} MB =="
      echo "Test w dzialajacym systemie nie obejmuje calej pamieci - przy dalszych problemach wybierz test 2."
    else
      echo; echo "== Wynik: WYKRYTO BLEDY PAMIECI - problem sprzetowy (modul RAM, podkrecenie XMP/EXPO) =="
    fi
  fi ;;
2)
  poz=$(memtest_poz)
  if [ -z "$poz" ]; then
    echo "Brak memtest86+ w menu GRUB."
    case "$pm" in pacman) pak="memtest86+-efi" ; [ -d /sys/firmware/efi ] || pak="memtest86+" ;; *) pak="memtest86+" ;; esac
    if pytaj "Zainstalowac $pak?"; then
      zainstaluj "$pak"
      if command -v update-grub >/dev/null; then sudo update-grub >/dev/null 2>&1
      elif command -v grub2-mkconfig >/dev/null && [ -n "$grubcfg" ]; then sudo grub2-mkconfig -o "$grubcfg" >/dev/null 2>&1
      elif command -v grub-mkconfig >/dev/null && [ -n "$grubcfg" ]; then sudo grub-mkconfig -o "$grubcfg" >/dev/null 2>&1
      fi
      poz=$(memtest_poz)
    fi
  fi
  if [ -z "$poz" ]; then
    echo "Nie znaleziono memtest86+ w menu startowym (inny bootloader niz GRUB?)."
    echo "Pobierz memtest86+ na pendrive (memtest.org) i uruchom z niego komputer."
  else
    echo "Pozycja w menu: $poz"
    [ -d /sys/firmware/efi ] && command -v mokutil >/dev/null && mokutil --sb-state 2>/dev/null | grep -qi enabled &&
      echo "UWAGA: wlaczony Secure Boot - memtest86+ moze sie nie uruchomic (wylacz Secure Boot w UEFI na czas testu)."
    if command -v grub-reboot >/dev/null; then gr=grub-reboot; else gr=grub2-reboot; fi
    if sudo "$gr" "$poz"; then echo "Test zaplanowany na nastepne uruchomienie (jednorazowo)."
    else echo "Nie udalo sie zaplanowac - przy starcie wybierz recznie z menu GRUB: $poz (menu: przytrzymaj Shift / Esc)"; fi
    echo "W trakcie testu: Esc konczy test i uruchamia komputer ponownie. 1 pelny przebieg wystarcza na start."
    pytaj "Uruchomic ponownie teraz?" && sudo systemctl reboot
  fi ;;
*) echo "Bez testu." ;;
esac
