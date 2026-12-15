#!/bin/bash
# =============================================================================
#  linux_hwtest.sh - diagnostyka systemu Linux i podzespolow
#
#  Najpierw wykrywa sprzet (sysfs, /proc, lsblk, lspci), potem uruchamia testy
#  dopasowane do tego, co znalazl:
#    SYSTEM   - nieudane uslugi, oczekujace aktualizacje, restart, obciazenie,
#               synchronizacja czasu, skazenie jadra, zrzuty awarii, pstore
#    CPU      - obciazenie wszystkich watkow + weryfikacja wynikow obliczen,
#               throttling (spadek wydajnosci, liczniki, czestotliwosc),
#               temperatury i wentylatory przed/po obciazeniu
#    RAM      - zajetosc, SWAP, test wzorcow zapisu/odczytu, EDAC, moduly (sudo)
#    DYSKI    - SMART (smartctl, sudo), zapis+odczyt z pominieciem cache
#               (O_DIRECT) i weryfikacja danych, wolne miejsce/inody, tryb ro
#    BATERIA  - kondycja, cykle, stan ladowania, zasilacz
#    GPU/EKRAN, AUDIO, KAMERA, KLAWIATURA/GLADZIK, BLUETOOTH, WI-FI, SIEC, USB,
#    LOG JADRA (MCE, AER, bledy I/O, GPU, USB, przegrzanie, OOM)
#
#  Dziala bez sudo; z sudo (opcja -s albo pytanie w trybie -i) dochodza SMART,
#  pelny log jadra i dane modulow RAM.
#  Kody wyjscia: 0 = wszystko OK, 1 = ostrzezenia, 2 = bledy krytyczne
# =============================================================================

VERSION="1.0"
MODE="standard"
INTERACTIVE=0
JSON_OUTPUT=0
NO_COLOR=0
SAVE_REPORT=1
USE_SUDO=0

usage() {
  cat <<'USAGE'
Uzycie: linux_hwtest.sh [opcje]
  -q, --quick        szybki test (~30 s): krotki stres CPU, maly test RAM/dysku
  -f, --full         pelny test (~5 min): 2 min stresu CPU, wieksze testy
                     RAM/dysku, aktualizacje firmware (fwupd)
  -i, --interactive  testy z udzialem uzytkownika: glosnik, ekran (martwe
                     piksele), kamera, klawiatura; pyta tez o sudo
  -s, --sudo         uzyj sudo (SMART, log jadra, moduly RAM) bez pytania
      --json         wynik w formacie JSON (stdout)
      --no-color     bez kolorow
      --no-report    nie zapisuj raportu do pliku w katalogu domowym
  -h, --help         ta pomoc
Kody wyjscia: 0 = OK, 1 = ostrzezenia, 2 = bledy krytyczne
USAGE
}

while [ $# -gt 0 ]; do
  case "$1" in
    -q|--quick)       MODE=quick ;;
    -f|--full)        MODE=full ;;
    -i|--interactive) INTERACTIVE=1 ;;
    -s|--sudo)        USE_SUDO=1 ;;
    --json)           JSON_OUTPUT=1 ;;
    --no-color)       NO_COLOR=1 ;;
    --no-report)      SAVE_REPORT=0 ;;
    -h|--help)        usage; exit 0 ;;
    *) printf 'Nieznana opcja: %s\n\n' "$1" >&2; usage >&2; exit 64 ;;
  esac
  shift
done

if [ "$(uname -s)" != "Linux" ] && [ -z "${HWTEST_FORCE:-}" ]; then
  echo "Ten skrypt dziala tylko na Linuxie." >&2
  exit 64
fi

# Wyjscie narzedzi zawsze po angielsku (parsowanie), komunikaty skryptu sa ASCII
export LC_ALL=C

case "$MODE" in
  quick)    CPU_SECS=10;  RAM_CAP_MB=256;  DISK_MB=256  ;;
  standard) CPU_SECS=30;  RAM_CAP_MB=1024; DISK_MB=1024 ;;
  full)     CPU_SECS=120; RAM_CAP_MB=4096; DISK_MB=4096 ;;
esac

# Interaktywnie tylko gdy jest terminal
if [ "$INTERACTIVE" -eq 1 ] && ! { : </dev/tty; } 2>/dev/null; then
  INTERACTIVE=0
fi

# ----------------------------------------------------------------- kolory ---
if [ "$NO_COLOR" -eq 0 ] && [ "$JSON_OUTPUT" -eq 0 ] && [ -t 1 ]; then
  C_RESET=$'\033[0m'; C_BOLD=$'\033[1m'; C_DIM=$'\033[2m'
  C_OK=$'\033[32m'; C_WARN=$'\033[33m'; C_CRIT=$'\033[31m'; C_INFO=$'\033[36m'
else
  C_RESET=""; C_BOLD=""; C_DIM=""; C_OK=""; C_WARN=""; C_CRIT=""; C_INFO=""
fi
if [ "$NO_COLOR" -eq 0 ] && [ -t 2 ]; then
  P_RESET=$'\033[0m'; P_BOLD=$'\033[1m'; P_DIM=$'\033[2m'; P_ASK=$'\033[33m'
else
  P_RESET=""; P_BOLD=""; P_DIM=""; P_ASK=""
fi

# --------------------------------------------------------- stan i sprzatanie --
TMPD=$(mktemp -d "${TMPDIR:-/tmp}/linux_hwtest.XXXXXX") || exit 1
DISK_FILE="$HOME/.linux_hwtest_io.$$"
BG_PIDS=""
SCREEN_DIRTY=0
SUDO=""

cleanup() {
  local p
  for p in $BG_PIDS; do kill "$p" 2>/dev/null; done
  [ "$SCREEN_DIRTY" -eq 1 ] && printf '\033[0m\033[2J\033[H\033[?25h' >/dev/tty 2>/dev/null
  rm -f "$DISK_FILE"
  rm -rf "$TMPD"
}
trap cleanup EXIT
trap 'echo; echo "Przerwano." >&2; exit 130' INT TERM

EXIT_CODE=0
N=0
CNT_OK=0; CNT_WARN=0; CNT_CRIT=0; CNT_INFO=0; CNT_SKIP=0

have()  { command -v "$1" >/dev/null 2>&1; }
isnum() { case "$1" in ''|*[!0-9]*) return 1 ;; esac; return 0; }
step()  { printf '%s>>%s %s\n' "$P_BOLD" "$P_RESET" "$*" >&2; }
note()  { printf '   %s%s%s\n' "$P_DIM" "$*" "$P_RESET" >&2; }
rd()    { [ -r "$1" ] && head -n 1 "$1" 2>/dev/null | tr -d '\000' | sed 's/[[:space:]]*$//'; }
join_lines() { awk 'NF { printf "%s%s", (n++ ? ", " : ""), $0 } END { print "" }'; }
count_lines() { awk 'NF' | wc -l | tr -d ' '; }

rank() {
  case "$1" in CRIT) echo 4 ;; WARN) echo 3 ;; OK) echo 2 ;; INFO) echo 1 ;; *) echo 0 ;; esac
}

# record POZIOM PODZESPOL PODSUMOWANIE SZCZEGOLY
record() {
  R_LVL[$N]=$1; R_COMP[$N]=$2; R_SUM[$N]=$3; R_DET[$N]=$4
  N=$((N + 1))
  case "$1" in
    CRIT) EXIT_CODE=2; CNT_CRIT=$((CNT_CRIT + 1)) ;;
    WARN) [ "$EXIT_CODE" -lt 1 ] && EXIT_CODE=1; CNT_WARN=$((CNT_WARN + 1)) ;;
    OK)   CNT_OK=$((CNT_OK + 1)) ;;
    INFO) CNT_INFO=$((CNT_INFO + 1)) ;;
    SKIP) CNT_SKIP=$((CNT_SKIP + 1)) ;;
  esac
}

# Zbieranie problemow w obrebie jednego testu
begin_check() { L=OK; ISS=""; }
issue() {
  [ "$(rank "$1")" -gt "$(rank "$L")" ] && L=$1
  ISS="${ISS:+$ISS; }$2"
}
# finish KOMPONENT "podsumowanie gdy OK" "szczegoly"
finish() {
  if [ -z "$ISS" ]; then record "$L" "$1" "$2" "$3"; else record "$L" "$1" "$ISS" "$3"; fi
}

# ask "pytanie" -> 0 tak, 1 nie, 2 pominieto
ask() {
  local a
  printf '   %s?%s %s %s[t/n, Enter = pomin]:%s ' "$P_ASK" "$P_RESET" "$1" "$P_DIM" "$P_RESET" >/dev/tty
  read -r a </dev/tty || return 2
  case "$a" in [tTyY]*) return 0 ;; [nN]*) return 1 ;; *) return 2 ;; esac
}

progress_wait() { # $1 = czas konca (epoch), $2 = etykieta
  local now left
  while :; do
    now=$(date +%s); left=$(( $1 - now ))
    [ "$left" -le 0 ] && break
    [ -t 2 ] && printf '\r   %s: pozostalo %3ds ' "$2" "$left" >&2
    sleep 1
  done
  [ -t 2 ] && printf '\r%40s\r' "" >&2
}

gt() { awk -v a="$1" -v b="$2" 'BEGIN { exit !(a > b) }'; }  # a > b (liczby rzeczywiste)

# ===================================================================== SUDO ==
setup_sudo() {
  have sudo || return
  if [ "$(id -u)" -eq 0 ]; then SUDO=""; HAVE_ROOT=1; return; fi
  if sudo -n true 2>/dev/null; then
    SUDO="sudo -n"
  elif [ "$USE_SUDO" -eq 1 ] || { [ "$INTERACTIVE" -eq 1 ] && \
       ask "Uzyc sudo? Dochodza: SMART dyskow, pelny log jadra, moduly RAM"; }; then
    sudo -v </dev/tty && SUDO="sudo -n"
  fi
  if [ -n "$SUDO" ]; then
    HAVE_ROOT=1
    # podtrzymuj waznosc sudo w trakcie dlugich testow
    ( while sleep 50; do sudo -n true 2>/dev/null || exit; done ) &
    BG_PIDS="$BG_PIDS $!"
  fi
}
HAVE_ROOT=0
[ "$(id -u)" -eq 0 ] && HAVE_ROOT=1
as_root() { if [ "$(id -u)" -eq 0 ]; then "$@"; else $SUDO "$@"; fi; }

# ======================================================== WYKRYWANIE SPRZETU =
detect_system() {
  step "Wykrywanie sprzetu (sysfs, /proc, lsblk, lspci)..."
  local os_name dmi_v dmi_p dmi_ver chassis up_s

  os_name=""
  [ -r /etc/os-release ] && os_name=$(. /etc/os-release; printf '%s' "${PRETTY_NAME:-$NAME}")
  OS_NAME=${os_name:-Linux}
  KERNEL=$(uname -r)
  ARCH=$(uname -m)

  dmi_v=$(rd /sys/class/dmi/id/sys_vendor)
  dmi_p=$(rd /sys/class/dmi/id/product_name)
  dmi_ver=$(rd /sys/class/dmi/id/product_version)
  case "$dmi_ver" in ""|"None"|"Not Specified"|"To be filled"*|"System Version"|"Default string") dmi_ver="" ;; esac
  # Lenovo trzyma czytelna nazwe modelu w product_version
  [ "$dmi_v" = "LENOVO" ] && [ -n "$dmi_ver" ] && dmi_p="$dmi_ver ($dmi_p)"
  MODEL="$dmi_v $dmi_p"
  [ -z "${MODEL// /}" ] && MODEL=$(rd /proc/device-tree/model)
  [ -z "${MODEL// /}" ] && MODEL="Komputer"
  BIOS="$(rd /sys/class/dmi/id/bios_version) ($(rd /sys/class/dmi/id/bios_date))"
  [ "$BIOS" = " ()" ] && BIOS=""

  CPU_MODEL=$(awk -F': *' '/^model name/ { print $2; exit }' /proc/cpuinfo)
  [ -z "$CPU_MODEL" ] && have lscpu && CPU_MODEL=$(lscpu | awk -F': *' '/^Model name/ { print $2; exit }')
  [ -z "$CPU_MODEL" ] && CPU_MODEL=$(awk -F': *' '/^(Hardware|Model)/ { print $2; exit }' /proc/cpuinfo)
  CPU_MODEL=$(printf '%s' "${CPU_MODEL:-?}" | tr -s ' ')
  NCPU=$(nproc 2>/dev/null); isnum "$NCPU" || NCPU=$(grep -c '^processor' /proc/cpuinfo)
  isnum "$NCPU" && [ "$NCPU" -gt 0 ] || NCPU=1
  MEM_MB=$(awk '/^MemTotal:/ { printf "%d", $2 / 1024 }' /proc/meminfo)

  VIRT=""
  have systemd-detect-virt && VIRT=$(systemd-detect-virt 2>/dev/null | head -n 1)
  [ -z "$VIRT" ] && VIRT="none"
  IS_VM=0; [ "$VIRT" != "none" ] && [ -n "$VIRT" ] && IS_VM=1

  # Baterie systemowe (bez baterii myszy/klawiatur: scope=Device)
  BATS=""
  local b
  for b in /sys/class/power_supply/*; do
    [ "$(rd "$b/type")" = "Battery" ] || continue
    [ "$(rd "$b/scope")" = "Device" ] && continue
    BATS="$BATS $b"
  done
  chassis=$(rd /sys/class/dmi/id/chassis_type)
  IS_LAPTOP=0
  case "$chassis" in 8|9|10|11|14|30|31|32) IS_LAPTOP=1 ;; esac
  [ -n "$BATS" ] && IS_LAPTOP=1
  [ "$IS_VM" -eq 1 ] && IS_LAPTOP=0

  up_s=$(awk '{ printf "%d", $1 }' /proc/uptime)
  UPTIME="$((up_s / 86400))d $(((up_s % 86400) / 3600))h $(((up_s % 3600) / 60))m"
  SESSION="${XDG_CURRENT_DESKTOP:-brak}/${XDG_SESSION_TYPE:-tty}"

  record INFO "SYSTEM" "$MODEL" \
    "$OS_NAME | jadro $KERNEL ($ARCH) | $CPU_MODEL | ${NCPU} watkow | RAM $(awk -v m="$MEM_MB" 'BEGIN { printf "%.1f", m / 1024 }') GB | uptime $UPTIME | sesja $SESSION${BIOS:+ | BIOS $BIOS}"
  [ "$IS_VM" -eq 1 ] && record INFO "WIRTUALIZ." "Maszyna wirtualna ($VIRT)" \
    "testy sprzetowe dotycza wirtualnego sprzetu - SMART, temperatury i bateria niedostepne"

  # Log jadra (biezacy rozruch) - uzywany przez kilka testow
  KLOG="$TMPD/klog"; KLOG_SRC=""
  if [ "$HAVE_ROOT" -eq 1 ] && have journalctl && as_root journalctl -k -b -q --no-pager > "$KLOG" 2>/dev/null && [ -s "$KLOG" ]; then
    KLOG_SRC="sudo journalctl -k -b"
  elif have journalctl && journalctl -k -b -q --no-pager > "$KLOG" 2>/dev/null && [ -s "$KLOG" ]; then
    KLOG_SRC="journalctl -k -b"
  elif dmesg > "$KLOG" 2>/dev/null && [ -s "$KLOG" ]; then
    KLOG_SRC="dmesg"
  elif [ -n "$SUDO" ] && $SUDO dmesg > "$KLOG" 2>/dev/null && [ -s "$KLOG" ]; then
    KLOG_SRC="sudo dmesg"
  else
    : > "$KLOG"
  fi
}

# ============================================================ STAN SYSTEMU ==
test_os() {
  step "System: uslugi, aktualizacje, restart, czas, obciazenie..."
  local failed nf upd sec rr load1 ntp taint t_issues

  # Nieudane uslugi systemd
  if have systemctl && [ -d /run/systemd/system ]; then
    failed=$(systemctl --failed --no-legend --plain 2>/dev/null | awk '{ print $1 }')
    nf=$(printf '%s\n' "$failed" | count_lines)
    if [ "$nf" -gt 0 ]; then
      record WARN "USLUGI" "${nf} nieudanych uslug systemd" "$(printf '%s\n' "$failed" | head -n 8 | join_lines) | szczegoly: systemctl status <nazwa>"
    else
      record OK "USLUGI" "Wszystkie uslugi systemd dzialaja" "systemctl --failed: brak"
    fi
  fi

  # Oczekujace aktualizacje (bez pobierania list - korzysta z ostatniego odswiezenia)
  upd=""; sec=""
  if have apt-get; then
    apt-get -s -o Debug::NoLocking=1 upgrade 2>/dev/null | grep '^Inst ' > "$TMPD/apt.upd"
    upd=$(count_lines < "$TMPD/apt.upd")
    sec=$(grep -ci 'security' "$TMPD/apt.upd")
  elif have dnf; then
    note "dnf check-update (moze potrwac kilkanascie sekund)..."
    upd=$(timeout 90 dnf -q check-update 2>/dev/null | awk 'NF == 3 && $1 ~ /\./' | count_lines)
  elif have checkupdates; then
    upd=$(timeout 90 checkupdates 2>/dev/null | count_lines)
  elif have pacman; then
    upd=$(pacman -Qu 2>/dev/null | count_lines)
  fi
  if isnum "$upd"; then
    if [ "$upd" -gt 0 ]; then
      record WARN "AKTUALIZACJE" "${upd} pakietow do aktualizacji${sec:+ (bezpieczenstwa: $sec)}" \
        "uruchom badusb/linux/aktualizacja-linux.txt lub menedzer pakietow"
    else
      record OK "AKTUALIZACJE" "System aktualny" "wedlug ostatnio pobranej listy pakietow"
    fi
  fi
  if have flatpak; then
    upd=$(timeout 30 flatpak remote-ls --updates 2>/dev/null | count_lines)
    isnum "$upd" && [ "$upd" -gt 0 ] && record INFO "FLATPAK" "${upd} aplikacji Flatpak do aktualizacji" "flatpak update"
  fi

  # Wymagany restart
  rr=""
  [ -f /var/run/reboot-required ] && rr="flaga /var/run/reboot-required"
  [ -d "/usr/lib/modules/$KERNEL" ] || [ -d "/lib/modules/$KERNEL" ] || rr="zainstalowano nowsze jadro niz dzialajace ($KERNEL)"
  [ -n "$rr" ] && record WARN "RESTART" "Wymagany restart systemu" "$rr"

  # Obciazenie przed testami
  load1=$(awk '{ print $1 }' /proc/loadavg)
  if gt "$load1" "$((NCPU * 2))"; then
    record WARN "OBCIAZENIE" "Bardzo wysokie obciazenie systemu (load ${load1})" \
      "$(ps -eo pcpu=,comm= --sort=-pcpu 2>/dev/null | head -n 3 | awk '{ printf "%s%s %s%%", (n++ ? ", " : ""), $2, $1 }') - wyniki testow wydajnosci moga byc zanizone"
  else
    record OK "OBCIAZENIE" "Obciazenie w normie" "load: $(cut -d' ' -f1-3 /proc/loadavg) przy ${NCPU} watkach"
  fi

  # Synchronizacja czasu
  if have timedatectl; then
    ntp=$(timedatectl show -p NTPSynchronized --value 2>/dev/null)
    case "$ntp" in
      yes) record OK "CZAS" "Zegar zsynchronizowany (NTP)" "$(date '+%Y-%m-%d %H:%M %Z')" ;;
      no)  record WARN "CZAS" "Zegar niezsynchronizowany z NTP" "zly czas psuje HTTPS/aktualizacje; mozliwa rozladowana bateria CMOS" ;;
    esac
  fi

  # Skazenie jadra (bity zwiazane z bledami)
  taint=$(rd /proc/sys/kernel/tainted)
  if isnum "$taint" && [ "$taint" -gt 0 ]; then
    t_issues=""
    [ $((taint & 16))  -ne 0 ] && t_issues="$t_issues, machine check (blad sprzetowy CPU/RAM)"
    [ $((taint & 128)) -ne 0 ] && t_issues="$t_issues, oops jadra"
    [ $((taint & 32))  -ne 0 ] && t_issues="$t_issues, zla strona pamieci"
    [ $((taint & 512)) -ne 0 ] && t_issues="$t_issues, ostrzezenie jadra (WARN)"
    [ $((taint & 1024)) -ne 0 ] && t_issues="$t_issues, blad firmware/ACPI"
    if [ $((taint & 48)) -ne 0 ]; then
      record CRIT "JADRO" "Jadro oznaczone jako skazone bledem sprzetowym" "tainted=$taint:${t_issues#,}"
    elif [ -n "$t_issues" ]; then
      record WARN "JADRO" "Jadro zglosilo blad w tym rozruchu" "tainted=$taint:${t_issues#,} | szczegoly w logu jadra"
    else
      record INFO "JADRO" "Zaladowane moduly spoza drzewa jadra" "tainted=$taint (np. sterownik NVIDIA, VirtualBox) - to nie usterka"
    fi
  fi
}

# =================================================================== BATERIA =
test_battery() {
  local b ac
  ac=""
  for b in /sys/class/power_supply/*; do
    case "$(rd "$b/type")" in Mains|USB) [ "$(rd "$b/online")" = "1" ] && ac=1 ;; esac
  done
  if [ -z "$BATS" ]; then
    [ "$IS_LAPTOP" -eq 1 ] && record CRIT "BATERIA" "Laptop bez wykrytej baterii" \
      "/sys/class/power_supply nie zawiera baterii - odlaczona lub uszkodzona"
    return
  fi
  step "Bateria: kondycja, cykle, ladowanie..."
  local full design now health cycles pct st tech vendor model det end name
  for b in $BATS; do
    name=$(basename "$b")
    begin_check
    full=$(rd "$b/energy_full"); design=$(rd "$b/energy_full_design")
    if ! isnum "$full"; then full=$(rd "$b/charge_full"); design=$(rd "$b/charge_full_design"); fi
    health=""
    if isnum "$full" && isnum "$design" && [ "$design" -gt 0 ]; then
      health=$(( full * 100 / design ))
    fi
    cycles=$(rd "$b/cycle_count"); [ "$cycles" = "0" ] && cycles=""   # 0 = firmware nie raportuje
    pct=$(rd "$b/capacity"); st=$(rd "$b/status")
    tech=$(rd "$b/technology"); vendor=$(rd "$b/manufacturer"); model=$(rd "$b/model_name")
    end=$(rd "$b/charge_control_end_threshold")
    if isnum "$health"; then
      if   [ "$health" -lt 60 ]; then issue CRIT "kondycja ${health}% - bateria do wymiany"
      elif [ "$health" -lt 80 ]; then issue WARN "kondycja ${health}% (ponizej progu 80%)"
      fi
    fi
    if isnum "$cycles" && [ "$cycles" -ge 1000 ]; then issue WARN "duza liczba cykli ($cycles)"; fi
    case "$(rd "$b/health")" in
      ""|Good|Unknown) ;;
      *) issue WARN "kontroler baterii: $(rd "$b/health")" ;;
    esac
    if isnum "$pct" && [ "$pct" -lt 10 ] && [ "$st" = "Discharging" ]; then
      issue WARN "krytycznie niski poziom naladowania (${pct}%)"
    fi
    if [ -n "$ac" ] && [ "$st" = "Not charging" ] && isnum "$pct" && [ "$pct" -lt 80 ]; then
      if isnum "$end" && [ "$pct" -ge $((end - 5)) ]; then :
      else issue WARN "zasilacz podlaczony, ale bateria nie laduje sie przy ${pct}%"
      fi
    fi
    det="kondycja: ${health:-?}%"
    isnum "$full" && det="$det ($(( full / 1000 ))/$(( design / 1000 )) $( [ -r "$b/energy_full" ] && echo mWh || echo mAh))"
    det="$det | cykle: ${cycles:-?} | naladowanie: ${pct:-?}% | stan: ${st:-?}${end:+ | limit ladowania: ${end}%}"
    [ -n "$vendor$model" ] && det="$det | ${vendor} ${model} ${tech}"
    finish "BATERIA $name" "Bateria sprawna" "$det"
  done
  if [ -n "$ac" ]; then
    record OK "ZASILACZ" "Zasilacz podlaczony" "stan baterii: $(rd "$(printf '%s' "$BATS" | awk '{ print $1 }')/status")"
  else
    record INFO "ZASILACZ" "Praca na baterii" "podlacz zasilacz, aby sprawdzic ladowanie"
  fi
}

# ================================================================ TERMIKA ====
# temps -> linie "czujnik temp_C" (hwmon + strefy ACPI), wartosci 1..150 C
read_temps() {
  local h n f v lbl
  for h in /sys/class/hwmon/hwmon*; do
    n=$(rd "$h/name")
    for f in "$h"/temp*_input; do
      [ -r "$f" ] || continue
      v=$(rd "$f"); isnum "$v" || continue
      lbl=$(rd "${f%_input}_label")
      awk -v v="$v" -v n="$n${lbl:+/$lbl}" 'BEGIN { t = v / 1000; if (t > 0 && t < 150) printf "%s %.0f\n", n, t }'
    done
  done
  for h in /sys/class/thermal/thermal_zone*; do
    v=$(rd "$h/temp"); isnum "$v" || continue
    awk -v v="$v" -v n="zone/$(rd "$h/type")" 'BEGIN { t = v / 1000; if (t > 0 && t < 150) printf "%s %.0f\n", n, t }'
  done
}
# Najwyzsza temperatura czujnika CPU (coretemp/k10temp/...), inaczej dowolnego
cpu_temp() {
  local t
  t=$(read_temps | awk '$1 ~ /^(coretemp|k10temp|zenpower|cpu_thermal|cpu-thermal|soc_thermal|x86_pkg_temp|zone\/x86_pkg_temp)/ && $2 > m { m = $2 } END { if (m) print m }')
  [ -z "$t" ] && t=$(read_temps | awk '$1 !~ /nvme|drivetemp|iwlwifi|amdgpu|nouveau|radeon|BAT/ && $2 > m { m = $2 } END { if (m) print m }')
  printf '%s' "$t"
}
fans() {
  local f
  for f in /sys/class/hwmon/hwmon*/fan*_input; do
    [ -r "$f" ] && rd "$f"
  done
}
throttle_count() {
  cat /sys/devices/system/cpu/cpu*/thermal_throttle/*_throttle_count 2>/dev/null | awk '{ s += $1 } END { print s + 0 }'
}

# ====================================================================== CPU ==
CPU_EXPECT_MD5="7f614da9329cd3aebf59b91aadc30bf0"   # md5 z 64 MiB zer

cpu_worker() { # id polowa koniec
  local a=0 b=0 e=0 h now
  while :; do
    now=$(date +%s)
    [ "$now" -ge "$3" ] && break
    h=$(dd if=/dev/zero bs=1048576 count=64 2>/dev/null | md5sum 2>/dev/null | cut -d' ' -f1)
    [ "$h" = "$CPU_EXPECT_MD5" ] || e=$((e + 1))
    if [ "$now" -lt "$2" ]; then a=$((a + 1)); else b=$((b + 1)); fi
  done
  echo "$a $b $e" > "$TMPD/cpu.$1"
}

test_cpu() {
  step "CPU: obciazenie ${NCPU} watkow przez ${CPU_SECS}s z weryfikacja wynikow..."
  if ! have md5sum; then record SKIP "CPU" "Brak narzedzia md5sum - test pominiety" ""; return; fi
  local h t0c t1c thr0 thr1 fmax fcur gov start end mid i pids=""
  h=$(dd if=/dev/zero bs=1048576 count=64 2>/dev/null | md5sum | cut -d' ' -f1)
  if [ "$h" != "$CPU_EXPECT_MD5" ]; then
    record CRIT "CPU" "Bledny wynik obliczen juz w tescie wstepnym" "oczekiwano $CPU_EXPECT_MD5, otrzymano ${h:-nic}"
    return
  fi
  t0c=$(cpu_temp); thr0=$(throttle_count)
  fmax=$(cat /sys/devices/system/cpu/cpu*/cpufreq/cpuinfo_max_freq 2>/dev/null | sort -n | tail -n 1)
  gov=$(rd /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor)

  start=$(date +%s); end=$((start + CPU_SECS)); mid=$((start + CPU_SECS / 2))
  i=0
  while [ "$i" -lt "$NCPU" ]; do
    cpu_worker "$i" "$mid" "$end" &
    pids="$pids $!"
    i=$((i + 1))
  done
  BG_PIDS="$BG_PIDS $pids"
  # probka czestotliwosci i temperatury w 3/4 testu (pelne obciazenie)
  progress_wait $((start + CPU_SECS * 3 / 4)) "CPU"
  fcur=$(cat /sys/devices/system/cpu/cpu*/cpufreq/scaling_cur_freq 2>/dev/null | awk '{ s += $1; n++ } END { if (n) printf "%d", s / n }')
  t1c=$(cpu_temp)
  FANS_LOAD=$(fans | join_lines)
  progress_wait "$end" "CPU"
  # shellcheck disable=SC2086
  wait $pids 2>/dev/null
  thr1=$(throttle_count)

  local a=0 b=0 e=0 missing=0 x y z total mbs drop dtxt fpct=""
  i=0
  while [ "$i" -lt "$NCPU" ]; do
    if [ -s "$TMPD/cpu.$i" ]; then
      read -r x y z < "$TMPD/cpu.$i"
      a=$((a + x)); b=$((b + y)); e=$((e + z))
    else
      missing=$((missing + 1))
    fi
    i=$((i + 1))
  done
  total=$((a + b))
  mbs=$(( total * 64 / CPU_SECS ))
  drop=0; [ "$a" -gt 0 ] && drop=$(( (a - b) * 100 / a ))
  isnum "$fmax" && isnum "$fcur" && [ "$fmax" -gt 0 ] && fpct=$(( fcur * 100 / fmax ))

  begin_check
  [ "$e" -gt 0 ]       && issue CRIT "$e blednych wynikow obliczen pod obciazeniem (niestabilny CPU/RAM)"
  [ "$missing" -gt 0 ] && issue CRIT "$missing watkow testowych nie zakonczylo pracy"
  [ "$total" -eq 0 ]   && issue CRIT "nie wykonano zadnej iteracji testu"
  if   [ "$drop" -ge 50 ]; then issue WARN "wydajnosc spadla o ${drop}% w trakcie testu (silny throttling - sprawdz chlodzenie)"
  elif [ "$drop" -ge 30 ]; then issue WARN "wydajnosc spadla o ${drop}% w trakcie testu (throttling termiczny)"
  fi
  if isnum "$thr0" && isnum "$thr1" && [ "$thr1" -gt "$thr0" ]; then
    issue WARN "CPU zglosil $((thr1 - thr0)) zdarzen throttlingu termicznego"
  fi
  if [ -n "$fpct" ] && [ "$fpct" -lt 40 ] && [ "$IS_VM" -eq 0 ]; then
    issue WARN "pod obciazeniem CPU pracuje na ${fpct}% max. czestotliwosci (przegrzanie, zasilanie lub tryb oszczedzania)"
  fi
  if [ "$drop" -ge 0 ]; then dtxt="-${drop}%"; else dtxt="+$((-drop))%"; fi
  finish "CPU" "Obliczenia poprawne i stabilne pod pelnym obciazeniem" \
    "${NCPU} watkow x ${CPU_SECS}s, ${total} iteracji, bledy: ${e}, ~${mbs} MB/s, wydajnosc 2. polowy: ${dtxt}$( [ -n "$fpct" ] && echo ", czestotliwosc pod obciazeniem: $((fcur / 1000)) MHz (${fpct}% max)")${gov:+, governor: $gov}"

  # Temperatury i wentylatory
  [ "$IS_VM" -eq 1 ] && return
  begin_check
  if isnum "$t1c"; then
    if   [ "$t1c" -ge 100 ]; then issue CRIT "temperatura CPU pod obciazeniem ${t1c} C (granica pracy)"
    elif [ "$t1c" -ge 95 ];  then issue WARN "wysoka temperatura CPU pod obciazeniem ${t1c} C"
    fi
  fi
  if isnum "$t0c" && [ "$t0c" -ge 80 ]; then issue WARN "wysoka temperatura CPU bez obciazenia ${t0c} C (kurz, pasta termoprzewodzaca, wentylator)"; fi
  if [ -n "$FANS_LOAD" ] && isnum "$t1c" && [ "$t1c" -ge 75 ] && \
     ! printf '%s' "$FANS_LOAD" | tr ',' '\n' | awk '$1 > 0 { f = 1 } END { exit !f }'; then
    issue CRIT "wentylator stoi (0 RPM) przy ${t1c} C"
  fi
  if [ -z "$t0c$t1c" ]; then
    record SKIP "TEMPERATURY" "Brak czujnikow temperatury CPU" "brak hwmon/thermal_zone (lm-sensors: sudo sensors-detect)"
  else
    finish "TEMPERATURY" "Temperatury w normie" \
      "CPU: ${t0c:-?} C bez obciazenia -> ${t1c:-?} C pod obciazeniem | wentylatory pod obciazeniem: ${FANS_LOAD:-brak czujnika} RPM | najgoretsze: $(read_temps | sort -k2 -n -r | head -n 3 | awk '{ printf "%s%s %s C", (n++ ? ", " : ""), $1, $2 }')"
  fi
}

# ====================================================================== RAM ==
RAM_PL='
use strict; use Time::HiRes qw(time);
my $mb = shift; my $B = 1048576; my $err = 0; my $t0 = time;
srand(1337);
my @pat = ("\x00" x $B, "\xFF" x $B, "\xAA" x $B, "\x55" x $B,
           join("", map { chr } 0 .. 255) x 4096,
           pack("N*", map { int(rand(4294967296)) } 1 .. $B / 4));
for my $p (@pat) {
  my $s = $p x $mb;
  for (my $i = 0; $i < $mb; $i++) { $err++ if substr($s, $i * $B, $B) ne $p; }
  my $inv = ~$p; $s = $inv x $mb;
  for (my $i = 0; $i < $mb; $i++) { $err++ if substr($s, $i * $B, $B) ne $inv; }
  undef $s;
}
printf "%d %.2f\n", $err, time - $t0;
'

test_ram() {
  step "RAM: zajetosc, SWAP, EDAC, test wzorcow..."
  local avail_mb avail_pct swap_t swap_f swap_mb det ce ue mods
  avail_mb=$(awk '/^MemAvailable:/ { printf "%d", $2 / 1024 }' /proc/meminfo)
  swap_t=$(awk '/^SwapTotal:/ { print $2 }' /proc/meminfo); swap_f=$(awk '/^SwapFree:/ { print $2 }' /proc/meminfo)
  swap_mb=$(( (swap_t - swap_f) / 1024 ))
  avail_pct=$(( avail_mb * 100 / (MEM_MB > 0 ? MEM_MB : 1) ))
  begin_check
  if   [ "$avail_pct" -lt 10 ]; then issue CRIT "krytycznie malo wolnej pamieci (${avail_pct}%)"
  elif [ "$avail_pct" -lt 20 ]; then issue WARN "malo wolnej pamieci (${avail_pct}%)"
  fi
  if   [ "$swap_mb" -gt 8192 ]; then issue WARN "bardzo duze uzycie SWAP (${swap_mb} MB)"
  elif [ "$swap_mb" -gt 2048 ]; then issue WARN "podwyzszone uzycie SWAP (${swap_mb} MB)"
  fi
  finish "PAMIEC" "Zajetosc pamieci w normie" "dostepne: ${avail_mb} MB (${avail_pct}%) z ${MEM_MB} MB | SWAP uzyty: ${swap_mb} MB z $((swap_t / 1024)) MB"

  # Korekcja bledow (serwery/stacje z ECC)
  if [ -d /sys/devices/system/edac/mc ] && ls /sys/devices/system/edac/mc/mc* >/dev/null 2>&1; then
    ce=$(cat /sys/devices/system/edac/mc/mc*/ce_count 2>/dev/null | awk '{ s += $1 } END { print s + 0 }')
    ue=$(cat /sys/devices/system/edac/mc/mc*/ue_count 2>/dev/null | awk '{ s += $1 } END { print s + 0 }')
    if   [ "$ue" -gt 0 ]; then record CRIT "RAM ECC" "${ue} nienaprawialnych bledow pamieci (EDAC)" "korygowane: $ce - wymien modul"
    elif [ "$ce" -gt 0 ]; then record WARN "RAM ECC" "${ce} korygowanych bledow pamieci (EDAC)" "modul moze sie psuc - obserwuj"
    else record OK "RAM ECC" "Brak bledow ECC" "EDAC: ce=0, ue=0"
    fi
  fi

  # Moduly (dmidecode wymaga root)
  if [ "$HAVE_ROOT" -eq 1 ] && have dmidecode; then
    mods=$(as_root dmidecode -t memory 2>/dev/null | awk -F': ' '
      /^Memory Device/ { d = 1; s = ""; t = ""; sp = ""; m = "" }
      d && /^\tSize:/ { s = $2 } d && /^\tType:/ { t = $2 } d && /^\tSpeed:/ { sp = $2 } d && /^\tManufacturer:/ { m = $2 }
      d && /^$/ { if (s !~ /No Module|^$/) printf "%s%s %s %s %s", (n++ ? ", " : ""), s, t, sp, m; d = 0 }
      END { print "" }')
    [ -n "$mods" ] && record INFO "MODULY RAM" "Zainstalowane moduly" "$mods"
  fi

  if ! have perl; then record SKIP "RAM" "Brak perl - test wzorcow pominiety" ""; return; fi
  local size=$RAM_CAP_MB lim out err secs speed
  lim=$((MEM_MB / 8)); [ "$lim" -lt "$size" ] && size=$lim
  lim=$((avail_mb / 3)); [ "$lim" -lt "$size" ] && size=$lim
  [ "$size" -lt 64 ] && size=64
  note "test wzorcow 0x00/0xFF/0xAA/0x55/sekwencja/losowy + negacje na ${size} MB"
  out=$(perl -e "$RAM_PL" "$size" 2>&1 | tail -n 1)
  err=$(printf '%s' "$out" | awk '{ print $1 }'); secs=$(printf '%s' "$out" | awk '{ print $2 }')
  if ! isnum "$err"; then
    record WARN "RAM" "Test wzorcow nie wykonal sie poprawnie" "$out"
    return
  fi
  speed=$(awk -v m="$size" -v s="$secs" 'BEGIN { if (s > 0) printf "%d", m * 24 / s; else print "?" }')
  begin_check
  [ "$err" -gt 0 ] && issue CRIT "wykryto $err uszkodzonych blokow 1 MB w tescie wzorcow"
  finish "RAM" "Zapis/odczyt wzorcow bez bledow" \
    "${size} MB x 12 wzorcow, bledy: ${err}, ${secs}s (~${speed} MB/s) | pelny test calej pamieci: memtest86+ z menu rozruchu"
}

# ==================================================================== DYSKI ==
sm_val() { printf '%s\n' "$SM" | awk -F': *' -v k="$1" 'index($0, k) == 1 { print $2; exit }'; }

test_storage() {
  step "Dyski: wykrywanie nosnikow i SMART..."
  local line name type size rota tran model dev det n=0 rc sm_issue hres pu me spare spth cw realloc pend unc poh temp kind
  if ! have lsblk; then record SKIP "DYSKI" "Brak lsblk" ""; return; fi
  while IFS= read -r line; do
    eval "$line"   # NAME="..." TYPE="..." ... (lsblk -P, wartosci w cudzyslowach)
    name=$NAME; type=$TYPE; size=$SIZE; rota=$ROTA; tran=$TRAN; model=$MODEL
    [ "$type" = "disk" ] || continue
    case "$name" in zram*|loop*|ram*|sr*|fd*) continue ;; esac
    n=$((n + 1)); dev="/dev/$name"
    kind="SSD"; [ "$rota" = "1" ] && kind="HDD"; case "$name" in nvme*) kind="NVMe" ;; mmcblk*) kind="eMMC/SD" ;; esac
    det="${model:-?}, ${size}, ${kind}, ${tran:-?}"
    begin_check

    if [ "$IS_VM" -eq 1 ]; then
      record INFO "DYSK $name" "Dysk wirtualny" "$det"
      continue
    fi
    if ! have smartctl; then
      record SKIP "DYSK $name" "SMART niedostepny - brak smartmontools" "$det | zainstaluj: smartmontools"
      continue
    fi
    if [ "$HAVE_ROOT" -eq 0 ]; then
      record SKIP "DYSK $name" "SMART wymaga sudo (uruchom z -s)" "$det"
      continue
    fi
    SM=$(as_root smartctl -H -A -l error "$dev" 2>/dev/null); rc=$?
    if printf '%s' "$SM" | grep -qi -e 'Unknown USB bridge' -e 'specify device type'; then
      SM=$(as_root smartctl -d sat -H -A -l error "$dev" 2>/dev/null); rc=$?
    fi
    if [ $((rc & 2)) -ne 0 ] || ! printf '%s' "$SM" | grep -qiE 'SMART overall-health|SMART Health Status'; then
      record INFO "DYSK $name" "Nosnik nie udostepnia SMART (typowe dla USB/kart SD)" "$det"
      continue
    fi
    hres=$(printf '%s\n' "$SM" | awk -F': *' '/overall-health self-assessment test result|SMART Health Status/ { print $2; exit }')
    case "$hres" in PASSED|OK) ;; *) issue CRIT "SMART: $hres - dysk moze wkrotce ulec awarii, zrob kopie zapasowa" ;; esac
    [ $((rc & 8)) -ne 0 ]  && issue CRIT "smartctl: dysk w stanie awarii (FAILING)"
    [ $((rc & 16)) -ne 0 ] && issue WARN "atrybuty SMART ponizej progu ostrzegawczego"
    [ $((rc & 32)) -ne 0 ] && issue WARN "atrybuty SMART byly w przeszlosci ponizej progu"
    [ $((rc & 64)) -ne 0 ] && issue WARN "dziennik bledow dysku zawiera wpisy"
    # NVMe
    pu=$(sm_val "Percentage Used" | tr -dc '0-9')
    me=$(sm_val "Media and Data Integrity Errors" | tr -dc '0-9')
    spare=$(sm_val "Available Spare:" | tr -dc '0-9'); spth=$(sm_val "Available Spare Threshold" | tr -dc '0-9')
    cw=$(sm_val "Critical Warning")
    poh=$(sm_val "Power On Hours" | tr -dc '0-9')
    temp=$(sm_val "Temperature:" | awk '{ print $1 }')
    # SATA/ATA
    realloc=$(printf '%s\n' "$SM" | awk '/Reallocated_Sector_Ct/ { print $NF; exit }')
    pend=$(printf '%s\n' "$SM" | awk '/Current_Pending_Sector/ { print $NF; exit }')
    unc=$(printf '%s\n' "$SM" | awk '/Offline_Uncorrectable/ { print $NF; exit }')
    [ -z "$poh" ] && poh=$(printf '%s\n' "$SM" | awk '/Power_On_Hours/ { print $10; exit }' | tr -dc '0-9')
    [ -z "$temp" ] && temp=$(printf '%s\n' "$SM" | awk '/Temperature_Celsius|Airflow_Temperature/ { print $10; exit }')
    [ -z "$pu" ] && pu=$(printf '%s\n' "$SM" | awk '/Percent_Lifetime_Remain|Wear_Leveling_Count|Media_Wearout_Indicator/ { v = $4 + 0; if (v > 0 && v <= 100) print 100 - v; exit }')
    if isnum "$pu"; then
      if   [ "$pu" -ge 100 ]; then issue CRIT "zuzycie SSD ${pu}% (przekroczona trwalosc)"
      elif [ "$pu" -ge 80 ];  then issue WARN "zuzycie SSD ${pu}%"
      fi
      det="$det | zuzycie: ${pu}%"
    fi
    isnum "$me" && [ "$me" -gt 0 ] && issue WARN "$me bledow integralnosci danych nosnika"
    isnum "$spare" && isnum "$spth" && [ "$spare" -le "$spth" ] && issue CRIT "rezerwa SSD ${spare}% <= prog ${spth}%"
    case "$cw" in ""|0x00|0) ;; *) issue CRIT "NVMe Critical Warning: $cw" ;; esac
    isnum "$realloc" && [ "$realloc" -gt 0 ] && issue WARN "$realloc realokowanych sektorow"
    isnum "$pend" && [ "$pend" -gt 0 ] && issue CRIT "$pend sektorow oczekujacych na realokacje"
    isnum "$unc" && [ "$unc" -gt 0 ] && issue CRIT "$unc sektorow nieczytelnych"
    if isnum "$temp"; then
      if [ "$temp" -ge 70 ]; then issue WARN "wysoka temperatura dysku ${temp} C"; fi
      det="$det | temp: ${temp} C"
    fi
    isnum "$poh" && det="$det | czas pracy: ${poh} h"
    det="$det | SMART: ${hres}"
    finish "DYSK $name" "Nosnik sprawny (SMART: ${hres})" "$det"
  done < <(lsblk -dnP -o NAME,TYPE,SIZE,ROTA,TRAN,MODEL 2>/dev/null)
  [ "$n" -eq 0 ] && record WARN "DYSKI" "Nie wykryto zadnego dysku" "lsblk nie zwrocil dyskow"

  # Wolne miejsce i inody na glownych systemach plikow
  local src fs size_k used_k avail_k pct mnt ipct opts
  while read -r src fs size_k used_k avail_k pct mnt; do
    case "$mnt" in /|/home|/boot|/boot/efi|/efi|/var|/tmp) ;; *) continue ;; esac
    pct=${pct%\%}; isnum "$pct" || continue
    local free=$((100 - pct)) avail_g
    avail_g=$(awk -v k="$avail_k" 'BEGIN { printf "%.1f", k / 1048576 }')
    case "$mnt" in
      /boot|/boot/efi|/efi)
        if [ "$free" -lt 10 ]; then record WARN "MIEJSCE $mnt" "Malo miejsca na partycji rozruchowej" "wolne: ${free}% (${avail_g} GB) - usun stare jadra"; fi
        continue ;;
    esac
    if   [ "$free" -lt 5 ];  then record CRIT "MIEJSCE $mnt" "Krytycznie malo wolnego miejsca" "wolne: ${free}% (${avail_g} GB), $fs"
    elif [ "$free" -lt 15 ]; then record WARN "MIEJSCE $mnt" "Malo wolnego miejsca" "wolne: ${free}% (${avail_g} GB), $fs"
    else record OK "MIEJSCE $mnt" "Ilosc wolnego miejsca prawidlowa" "wolne: ${free}% (${avail_g} GB), $fs"
    fi
    ipct=$(df -Pi "$mnt" 2>/dev/null | awk 'NR == 2 { gsub(/%/, "", $5); print $5 }')
    isnum "$ipct" && [ "$ipct" -ge 90 ] && record WARN "INODY $mnt" "Konczy sie liczba plikow (inody ${ipct}%)" "$fs"
    opts=$(findmnt -no OPTIONS "$mnt" 2>/dev/null)
    case ",$opts," in *,ro,*) record CRIT "SYSTEM PLIKOW" "$mnt zamontowany tylko do odczytu" "jadro przelacza system plikow w ro po bledach dysku - sprawdz log jadra" ;; esac
  done < <(df -PT -x tmpfs -x devtmpfs -x squashfs -x overlay -x efivarfs 2>/dev/null | awk 'NR > 1 { print $1, $2, $3, $4, $5, $6, $7 }')

  # Btrfs: liczniki bledow urzadzen
  if [ "$HAVE_ROOT" -eq 1 ] && have btrfs && findmnt -nt btrfs / >/dev/null 2>&1; then
    local bs
    bs=$(as_root btrfs device stats / 2>/dev/null | awk '$2 > 0')
    if [ -n "$bs" ]; then record CRIT "BTRFS" "Bledy urzadzen Btrfs" "$(printf '%s\n' "$bs" | join_lines)"
    else record OK "BTRFS" "Brak bledow Btrfs" "btrfs device stats /"
    fi
  fi
}

BLK_PL='
my $B = 1048576; srand(4242);
my $base = pack("N*", map { int(rand(4294967296)) } 1 .. $B / 4);
sub blk { my $i = shift; my $b = $base;
  substr($b, 0, 16) = pack("NNNN", $i, (~$i) & 0xffffffff, ($i * 2654435761) & 0xffffffff, 0xC0FFEE); $b }
'
WRITE_PL='
use strict; use IO::Handle; use Time::HiRes qw(time);
my ($file, $mb) = @ARGV;
'"$BLK_PL"'
open(my $fh, ">:raw", $file) or die "open: $!\n";
my $t0 = time;
for my $i (0 .. $mb - 1) { my $w = syswrite($fh, blk($i)); die "zapis bloku $i: $!\n" unless defined $w && $w == $B; }
$fh->sync or die "fsync: $!\n";
close($fh) or die "close: $!\n";
printf "%.0f\n", $mb / ((time - $t0) || 0.001);
'
VERIFY_PL='
use strict; use Time::HiRes qw(time);
my ($mb) = @ARGV;
'"$BLK_PL"'
binmode STDIN; my $err = 0; my $t0 = time;
for my $i (0 .. $mb - 1) {
  my $buf = "";
  while (length($buf) < $B) {
    my $r = sysread(STDIN, $buf, $B - length($buf), length($buf));
    die "odczyt bloku $i: $!\n" unless defined $r;
    last if $r == 0;
  }
  $err++ if $buf ne blk($i);
}
printf "%d %.0f\n", $err, $mb / ((time - $t0) || 0.001);
'

test_disk_io() {
  local mb=$DISK_MB avail out err wr rdsp direct="iflag=direct" ctxt="" lvl
  if ! have perl; then record SKIP "DYSK I/O" "Brak perl - test zapisu/odczytu pominiety" ""; return; fi
  avail=$(df -Pm "$HOME" 2>/dev/null | awk 'NR == 2 { print $4 }')
  if isnum "$avail"; then
    if [ "$avail" -lt $((mb + 4096)) ]; then mb=$(( (avail - 4096) / 2 )); fi
    if [ "$mb" -lt 64 ]; then
      record SKIP "DYSK I/O" "Za malo miejsca na test zapisu" "wolne: ${avail} MB"
      return
    fi
  fi
  step "Dysk: zapis ${mb} MB, odczyt z pominieciem cache (O_DIRECT) i weryfikacja danych..."
  wr=$(perl -e "$WRITE_PL" "$DISK_FILE" "$mb" 2>&1 | tail -n 1)
  if ! isnum "$wr"; then
    rm -f "$DISK_FILE"
    lvl=WARN; case "$wr" in *"Input/output"*) lvl=CRIT ;; esac
    record "$lvl" "DYSK I/O" "Test zapisu przerwany bledem" "$wr"
    return
  fi
  if ! dd if="$DISK_FILE" of=/dev/null bs=1048576 count=1 iflag=direct 2>/dev/null; then
    direct=""; ctxt=" (odczyt z cache - system plikow nie obsluguje O_DIRECT)"
  fi
  # shellcheck disable=SC2086
  out=$(dd if="$DISK_FILE" bs=1048576 $direct 2>"$TMPD/dd.err" | perl -e "$VERIFY_PL" "$mb" 2>&1 | tail -n 1)
  rm -f "$DISK_FILE"
  err=$(printf '%s' "$out" | awk '{ print $1 }'); rdsp=$(printf '%s' "$out" | awk '{ print $2 }')
  if ! isnum "$err"; then
    lvl=WARN; grep -qi 'Input/output' "$TMPD/dd.err" && lvl=CRIT
    record "$lvl" "DYSK I/O" "Test odczytu przerwany bledem" "$out $(head -c 200 "$TMPD/dd.err")"
    return
  fi
  begin_check
  [ "$err" -gt 0 ] && issue CRIT "$err blokow odczytanych z bledem - dane uszkodzone"
  local hdev hrota
  hdev=$(df -P "$HOME" 2>/dev/null | awk 'NR == 2 { print $1 }')
  hrota=$(lsblk -ndo ROTA "$(lsblk -npo PKNAME "$hdev" 2>/dev/null | head -n 1)" 2>/dev/null | head -n 1 | tr -d ' ')
  if [ "$hrota" = "0" ] && [ -n "$direct" ] && isnum "$rdsp" && [ "$IS_VM" -eq 0 ]; then
    [ "$wr" -lt 80 ] && issue WARN "bardzo wolny zapis na SSD (${wr} MB/s)"
    [ "$rdsp" -lt 150 ] && issue WARN "bardzo wolny odczyt z SSD (${rdsp} MB/s)"
  fi
  finish "DYSK I/O" "Zapis i odczyt poprawny, dane zgodne" \
    "${mb} MB w $HOME, zapis ~${wr} MB/s, odczyt ~${rdsp} MB/s${ctxt}, bledne bloki: ${err} (predkosci orientacyjne)"
}

# =============================================================== GPU / EKRAN =
test_gpu_display() {
  step "GPU i ekrany..."
  local c dev drv slot name n_gpu=0 conn st cname mode internal=0 n_disp=0 rend
  for c in /sys/class/drm/card[0-9]*; do
    case "$c" in *-*) continue ;; esac
    [ -e "$c/device" ] || continue
    n_gpu=$((n_gpu + 1))
    dev=$(readlink -f "$c/device"); slot=$(basename "$dev")
    drv=""; [ -e "$dev/driver" ] && drv=$(basename "$(readlink -f "$dev/driver")")
    name=""
    have lspci && name=$(lspci -s "$slot" 2>/dev/null | sed -E 's/^[^ ]+ [^:]+: //')
    [ -z "$name" ] && name="$(rd "$dev/vendor"):$(rd "$dev/device")"
    if [ -z "$drv" ]; then
      record WARN "GPU" "$name - brak sterownika" "karta bez sterownika jadra: brak akceleracji"
    else
      record OK "GPU" "$name" "sterownik: $drv | $(basename "$c")"
    fi
  done
  [ "$n_gpu" -eq 0 ] && record WARN "GPU" "Nie wykryto karty graficznej DRM" "/sys/class/drm nie zawiera kart - brak sterownika?"

  if have nvidia-smi; then
    local nv
    if nv=$(nvidia-smi --query-gpu=name,driver_version,temperature.gpu,pstate --format=csv,noheader 2>&1); then
      record OK "NVIDIA" "Sterownik NVIDIA dziala" "$nv"
    else
      record WARN "NVIDIA" "nvidia-smi nie moze polaczyc sie ze sterownikiem" "$(printf '%s' "$nv" | head -n 1) - czesto po aktualizacji jadra, pomaga restart"
    fi
  fi
  if have glxinfo && [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
    rend=$(glxinfo -B 2>/dev/null | awk -F': ' '/OpenGL renderer string/ { print $2; exit }')
    case "$rend" in
      "") ;;
      *llvmpipe*|*softpipe*|*"Software Rasterizer"*)
        [ "$IS_VM" -eq 0 ] && record WARN "OPENGL" "Renderowanie programowe ($rend)" "brak akceleracji GPU - problem ze sterownikiem" ;;
      *) record OK "OPENGL" "Akceleracja sprzetowa aktywna" "$rend" ;;
    esac
  fi

  for conn in /sys/class/drm/card*-*; do
    [ -r "$conn/status" ] || continue
    st=$(rd "$conn/status"); [ "$st" = "connected" ] || continue
    n_disp=$((n_disp + 1))
    cname=${conn##*/}; cname=${cname#card*-}
    mode=$(rd "$conn/modes")
    case "$cname" in eDP*|LVDS*|DSI*) internal=1 ;; esac
    record OK "EKRAN" "$cname: ${mode:-?}" "wlaczony: $(rd "$conn/enabled")"
  done
  if [ "$IS_LAPTOP" -eq 1 ] && [ "$internal" -eq 0 ] && [ "$n_gpu" -gt 0 ]; then
    record WARN "EKRAN" "Nie wykryto wbudowanego ekranu (eDP/LVDS)" "klapa zamknieta? jesli nie - mozliwa usterka matrycy/tasmy"
  fi
  [ "$INTERACTIVE" -eq 1 ] && [ "$n_disp" -gt 0 ] && test_display_interactive
}

test_display_interactive() {
  ask "Test ekranu (martwe piksele): wyswietle 6 pelnych kolorow. Najpierw wlacz pelny ekran terminala (F11). Zaczynamy?"
  [ $? -eq 0 ] || { record SKIP "EKRAN test" "Test martwych pikseli pominiety" ""; return; }
  local size rows cols c line r
  size=$(stty size </dev/tty 2>/dev/null); rows=${size% *}; cols=${size#* }
  isnum "$rows" || rows=50; isnum "$cols" || cols=200
  line=$(printf '%*s' "$cols" "")
  printf '   Kazdy kolor: obejrzyj ekran i nacisnij dowolny klawisz.\n' >/dev/tty
  sleep 1
  SCREEN_DIRTY=1
  for c in 196 46 21 231 16 244; do   # czerwony zielony niebieski bialy czarny szary
    printf '\033[?25l\033[48;5;%sm\033[H' "$c" >/dev/tty
    r=1
    while [ "$r" -lt "$rows" ]; do printf '%s\n' "$line" >/dev/tty; r=$((r + 1)); done
    printf '%s' "$line" >/dev/tty
    read -r -s -n 1 </dev/tty
  done
  printf '\033[0m\033[2J\033[H\033[?25h' >/dev/tty
  SCREEN_DIRTY=0
  ask "Czy widziales martwe/zablokowane piksele, plamy, pasy lub przebarwienia?"
  case $? in
    0) record WARN "EKRAN test" "Uzytkownik zglosil wady obrazu" "martwe piksele / plamy / pasy" ;;
    1) record OK   "EKRAN test" "Brak widocznych wad obrazu" "test 6 kolorow pelnoekranowych" ;;
    *) record SKIP "EKRAN test" "Brak odpowiedzi" "" ;;
  esac
}

# ==================================================================== AUDIO ==
test_audio() {
  step "Audio: karty dzwiekowe, serwer dzwieku..."
  local cards outs ins srv
  cards=$(awk -F' - ' '/^ *[0-9]+ \[/ { print $2 }' /proc/asound/cards 2>/dev/null | join_lines)
  outs=""; ins=""
  have aplay && outs=$(aplay -l 2>/dev/null | awk -F': ' '/^card [0-9]+:/ { sub(/ \[.*/, "", $3); print $3 }' | sort -u | join_lines)
  have arecord && ins=$(arecord -l 2>/dev/null | awk -F': ' '/^card [0-9]+:/ { sub(/ \[.*/, "", $3); print $3 }' | sort -u | join_lines)
  if [ -z "$cards" ]; then
    if [ "$IS_LAPTOP" -eq 1 ]; then
      record CRIT "AUDIO" "Nie wykryto karty dzwiekowej" "/proc/asound/cards jest pusty - brak sterownika lub firmware (sof-firmware)"
    else
      record INFO "AUDIO" "Brak kart dzwiekowych" ""
    fi
    return
  fi
  if [ "$IS_LAPTOP" -eq 1 ] && have arecord && [ -z "$ins" ]; then
    record WARN "AUDIO" "Nie wykryto mikrofonu" "karty: $cards"
  else
    record OK "AUDIO" "Karty dzwiekowe wykryte" "karty: $cards${outs:+ | wyjscia: $outs}${ins:+ | wejscia: $ins}"
  fi
  if have pactl; then
    if srv=$(pactl info 2>/dev/null | awk -F': ' '/^Server Name/ { print $2 }') && [ -n "$srv" ]; then
      record OK "DZWIEK" "Serwer dzwieku dziala" "$srv | domyslne wyjscie: $(pactl get-default-sink 2>/dev/null)"
    elif [ -n "${XDG_RUNTIME_DIR:-}" ]; then
      record WARN "DZWIEK" "Serwer dzwieku (PipeWire/PulseAudio) nie odpowiada" "systemctl --user status pipewire pulseaudio"
    fi
  fi

  [ "$INTERACTIVE" -eq 1 ] || return
  ask "Test glosnikow: odtworze 'Front Left' i 'Front Right' (ustaw glosnosc ok. 50%). Zaczynamy?"
  [ $? -eq 0 ] || { record SKIP "AUDIO test" "Test glosnikow pominiety" ""; return; }
  if have speaker-test; then
    timeout 15 speaker-test -t wav -c 2 -l 1 >/dev/null 2>&1
  elif have paplay && [ -f /usr/share/sounds/freedesktop/stereo/bell.oga ]; then
    paplay /usr/share/sounds/freedesktop/stereo/bell.oga 2>/dev/null
  else
    record SKIP "AUDIO test" "Brak speaker-test/paplay (alsa-utils)" ""; return
  fi
  ask "Czy slyszales wyraznie lewy i prawy kanal, bez trzaskow i znieksztalcen?"
  case $? in
    0) record OK   "AUDIO test" "Glosniki dzialaja poprawnie" "potwierdzone przez uzytkownika" ;;
    1) record CRIT "AUDIO test" "Brak dzwieku lub znieksztalcenia" "sprawdz wyjscie i wyciszenie w ustawieniach dzwieku; jesli poprawne - usterka glosnika" ;;
    *) record SKIP "AUDIO test" "Brak odpowiedzi" "" ;;
  esac
}

# =================================================================== KAMERA ==
test_camera() {
  local v cams first=""
  cams=""
  for v in /sys/class/video4linux/video*; do
    [ -e "$v" ] || continue
    [ "$(rd "$v/index")" = "0" ] || continue   # pomijaj wezly metadanych
    cams="$cams$(rd "$v/name")\n"
    [ -z "$first" ] && first="/dev/${v##*/}"
  done
  cams=$(printf '%b' "$cams" | sort -u | join_lines)
  if [ -z "$cams" ]; then
    [ "$IS_LAPTOP" -eq 1 ] && record WARN "KAMERA" "Nie wykryto kamery" "/sys/class/video4linux jest pusty (kamera wylaczona w BIOS/przelacznikiem?)"
    return
  fi
  record OK "KAMERA" "Kamera wykryta" "$cams ($first)"
  [ "$INTERACTIVE" -eq 1 ] || return
  local app=""
  for app in cheese snapshot guvcview mpv ffplay; do have "$app" && break; app=""; done
  if [ -z "$app" ]; then record SKIP "KAMERA test" "Brak aplikacji do podgladu (cheese, snapshot, guvcview, mpv)" ""; return; fi
  ask "Test kamery: otworze $app. Zamknij okno po sprawdzeniu obrazu. Zaczynamy?"
  [ $? -eq 0 ] || { record SKIP "KAMERA test" "Test obrazu pominiety" ""; return; }
  case "$app" in
    mpv)    mpv --really-quiet "av://v4l2:$first" >/dev/null 2>&1 & ;;
    ffplay) ffplay -loglevel quiet "$first" >/dev/null 2>&1 & ;;
    *)      "$app" >/dev/null 2>&1 & ;;
  esac
  local pid=$!
  ask "Czy obraz z kamery jest widoczny i ostry (dioda przy kamerze swieci)?"
  case $? in
    0) record OK   "KAMERA test" "Obraz z kamery poprawny" "potwierdzone przez uzytkownika" ;;
    1) record CRIT "KAMERA test" "Brak obrazu lub obraz wadliwy" "sprawdz przelacznik/zaslonke kamery; jesli w porzadku - usterka kamery/tasmy" ;;
    *) record SKIP "KAMERA test" "Brak odpowiedzi" "" ;;
  esac
  kill "$pid" 2>/dev/null
}

# ======================================================= KLAWIATURA/GLADZIK ==
test_input() {
  local kb tp
  # klawiatury: urzadzenia z obsluga kbd i diod (leds); gladziki po nazwie
  kb=$(awk '/^N: Name=/ { n = $0; sub(/^N: Name="/, "", n); sub(/"$/, "", n) }
            /^H: Handlers=/ { h = $0 }
            /^$/ { if (h ~ /kbd/ && h ~ /leds/) print n; h = "" }' /proc/bus/input/devices 2>/dev/null | sort -u)
  tp=$(awk -F'"' '/^N: Name=/ { print $2 }' /proc/bus/input/devices 2>/dev/null | grep -iE 'touchpad|trackpad|synaptics|elan|alps|trackpoint|mouse' | sort -u)
  if [ "$IS_LAPTOP" -eq 1 ]; then
    if printf '%s\n' "$kb" | grep -qiE 'AT Translated|AT Raw|i8042|internal|keyboard'; then
      record OK "KLAWIATURA" "Klawiatura wykryta" "$(printf '%s\n' "$kb" | join_lines)"
    else
      record WARN "KLAWIATURA" "Nie wykryto wbudowanej klawiatury" "urzadzenia: $(printf '%s\n' "$kb" | join_lines)"
    fi
    if printf '%s\n' "$tp" | grep -qiE 'touchpad|trackpad|synaptics|elan|alps'; then
      record OK "GLADZIK" "Gladzik wykryty" "$(printf '%s\n' "$tp" | join_lines)"
    else
      record WARN "GLADZIK" "Nie wykryto wbudowanego gladzika" "urzadzenia: $(printf '%s\n' "$tp" | join_lines)"
    fi
  else
    if [ -n "$kb" ]; then record OK "KLAWIATURA" "Klawiatura wykryta" "$(printf '%s\n' "$kb" | join_lines)"
    else record INFO "KLAWIATURA" "Nie wykryto klawiatury" ""
    fi
    [ -n "$tp" ] && record OK "MYSZ/GLADZIK" "Urzadzenie wskazujace wykryte" "$(printf '%s\n' "$tp" | join_lines)"
  fi

  [ "$INTERACTIVE" -eq 1 ] || return
  local want="qwertyuiopasdfghjklzxcvbnm1234567890" got missing try=1 i c
  while [ "$try" -le 2 ]; do
    printf '   %s?%s Test klawiatury: wpisz ponizszy ciag (kazdy klawisz raz) i nacisnij Enter\n       %s\n       > ' \
      "$P_ASK" "$P_RESET" "$want" >/dev/tty
    read -r got </dev/tty || { record SKIP "KLAW. test" "Brak odpowiedzi" ""; return; }
    [ -z "$got" ] && { record SKIP "KLAW. test" "Test klawiatury pominiety" ""; return; }
    got=$(printf '%s' "$got" | tr 'A-Z' 'a-z')
    missing=""
    i=0
    while [ "$i" -lt ${#want} ]; do
      c=${want:$i:1}
      case "$got" in *"$c"*) ;; *) missing="$missing $c" ;; esac
      i=$((i + 1))
    done
    [ -z "$missing" ] && break
    [ "$try" -eq 1 ] && printf '   Nie zarejestrowano:%s - sprobuj jeszcze raz.\n' "$missing" >/dev/tty
    try=$((try + 1))
  done
  if [ -z "$missing" ]; then
    record OK "KLAW. test" "Wszystkie klawisze liter i cyfr dzialaja" "36/36 klawiszy"
  else
    record WARN "KLAW. test" "Klawisze nie reaguja:${missing}" "nie zarejestrowano w 2 probach"
  fi
}

# ================================================================== RFKILL ===
# rfkill_state TYP -> "hard", "soft" albo "" (odblokowane / brak)
rfkill_state() {
  local r s=""
  for r in /sys/class/rfkill/rfkill*; do
    [ "$(rd "$r/type")" = "$1" ] || continue
    [ "$(rd "$r/hard")" = "1" ] && { echo hard; return; }
    [ "$(rd "$r/soft")" = "1" ] && s=soft
  done
  printf '%s' "$s"
}

# ================================================================ BLUETOOTH ==
test_bluetooth() {
  local h hcis="" rf pw ctrl
  for h in /sys/class/bluetooth/hci*; do
    [ -e "$h" ] && case "${h##*/}" in *:*) ;; *) hcis="$hcis ${h##*/}" ;; esac
  done
  rf=$(rfkill_state bluetooth)
  if [ -z "$hcis" ]; then
    if [ "$rf" = "hard" ]; then
      record WARN "BLUETOOTH" "Bluetooth zablokowany sprzetowo" "przelacznik/klawisz samolotu"
    elif [ "$IS_LAPTOP" -eq 1 ]; then
      record INFO "BLUETOOTH" "Nie wykryto kontrolera Bluetooth" "/sys/class/bluetooth jest pusty"
    fi
    return
  fi
  ctrl=""
  for h in $hcis; do
    ctrl="$ctrl $h($(basename "$(readlink -f "/sys/class/bluetooth/$h/device/driver" 2>/dev/null)" 2>/dev/null))"
  done
  pw=""
  have bluetoothctl && pw=$(timeout 5 bluetoothctl show 2>/dev/null | awk '/Powered:/ { print $2; exit }')
  case "$rf:$pw" in
    hard:*) record WARN "BLUETOOTH" "Kontroler wykryty, zablokowany sprzetowo" "rfkill hard block -$ctrl" ;;
    soft:*|*:no) record INFO "BLUETOOTH" "Kontroler wykryty, Bluetooth wylaczony" "wlacz, aby przetestowac -$ctrl" ;;
    *:yes) record OK "BLUETOOTH" "Kontroler dziala" "polaczone urzadzenia: $(timeout 5 bluetoothctl devices Connected 2>/dev/null | count_lines) -$ctrl" ;;
    *) record OK "BLUETOOTH" "Kontroler wykryty" "$ctrl" ;;
  esac
}

# =================================================================== WI-FI ===
test_wifi() {
  local i ifc="" drv rf st sig link rate freq det n=0
  for i in /sys/class/net/*; do
    [ -d "$i/wireless" ] || [ -e "$i/phy80211" ] || continue
    n=$((n + 1)); ifc=${i##*/}
    drv=$(basename "$(readlink -f "$i/device/driver" 2>/dev/null)" 2>/dev/null)
    det="$ifc | sterownik: ${drv:-?}"
    rf=$(rfkill_state wlan)
    if [ "$rf" = "hard" ]; then record WARN "WI-FI" "Karta zablokowana sprzetowo" "$det | przelacznik/klawisz samolotu"; continue; fi
    if [ "$rf" = "soft" ]; then record INFO "WI-FI" "Karta wykryta, Wi-Fi wylaczone" "$det - wlacz, aby przetestowac"; continue; fi
    st=$(rd "$i/operstate")
    if [ "$st" != "up" ]; then record INFO "WI-FI" "Karta dziala, brak polaczenia z siecia" "$det | stan: $st"; continue; fi
    sig=""; rate=""; freq=""
    if have iw; then
      link=$(iw dev "$ifc" link 2>/dev/null)
      sig=$(printf '%s\n' "$link" | awk '/signal:/ { print $2; exit }')
      rate=$(printf '%s\n' "$link" | awk -F': ' '/tx bitrate/ { print $2; exit }' | awk '{ print $1, $2 }')
      freq=$(printf '%s\n' "$link" | awk '/freq:/ { print $2; exit }')
    fi
    [ -z "$sig" ] && sig=$(awk -v d="$ifc:" '$1 == d { gsub(/\./, "", $4); print $4 }' /proc/net/wireless 2>/dev/null)
    begin_check
    if printf '%s' "$sig" | grep -qE '^-[0-9]+$'; then
      if   [ "$sig" -lt -75 ]; then issue WARN "bardzo slaby sygnal (${sig} dBm)"
      elif [ "$sig" -lt -67 ]; then issue WARN "slaby sygnal (${sig} dBm)"
      fi
    fi
    finish "WI-FI" "Polaczono, sygnal dobry" "$det | sygnal: ${sig:-?} dBm${freq:+ | ${freq} MHz}${rate:+ | $rate}"
  done
  [ "$n" -eq 0 ] && [ "$IS_LAPTOP" -eq 1 ] && record WARN "WI-FI" "Nie wykryto karty Wi-Fi" "brak interfejsu bezprzewodowego - brak sterownika/firmware?"
}

# ==================================================================== SIEC ===
pingstat() { # host -> "strata% srednie_ms"
  ping -c 4 -W 2 "$1" 2>/dev/null | awk '
    /packet loss/ { for (i = 1; i <= NF; i++) if ($i ~ /%$/) { gsub(/%/, "", $i); l = $i } }
    /^rtt|^round-trip/ { split($4, a, "/"); r = a[2] }
    END { printf "%d %s\n", (l == "" ? 100 : l), (r == "" ? "-" : r) }'
}

test_network() {
  step "Siec: Ethernet, router, Internet, DNS, HTTPS..."
  local i ifc gw g gl gr il ir dns http code htime sp dp
  for i in /sys/class/net/*; do
    ifc=${i##*/}
    [ -e "$i/device" ] || continue
    [ -d "$i/wireless" ] || [ -e "$i/phy80211" ] && continue
    [ "$(rd "$i/type")" = "1" ] || continue
    [ "$(rd "$i/carrier" 2>/dev/null)" = "1" ] || continue
    sp=$(rd "$i/speed"); dp=$(rd "$i/duplex")
    if isnum "$sp" && [ "$sp" -le 100 ] && [ "$sp" -gt 0 ]; then
      record WARN "ETHERNET" "$ifc: polaczenie tylko ${sp} Mb/s" "duplex: $dp | uszkodzony kabel/wtyk (gigabit wymaga 8 zyl) lub port 100 Mb/s"
    else
      record OK "ETHERNET" "$ifc: polaczenie aktywne" "${sp:-?} Mb/s, duplex: ${dp:-?}, sterownik: $(basename "$(readlink -f "$i/device/driver")")"
    fi
  done

  gw=$(ip route show default 2>/dev/null | awk '/^default/ { print $3; exit }')
  ifc=$(ip route show default 2>/dev/null | awk '/^default/ { for (i = 1; i < NF; i++) if ($i == "dev") print $(i + 1); exit }')
  if [ -z "$gw" ]; then
    record WARN "SIEC" "Brak polaczenia sieciowego (brak bramy domyslnej)" "testy Internetu pominiete"
    return
  fi
  begin_check
  g=$(pingstat "$gw"); gl=${g% *}; gr=${g#* }
  g=$(pingstat 1.1.1.1); il=${g% *}; ir=${g#* }
  dns=0; getent ahosts www.google.com >/dev/null 2>&1 && dns=1
  http=""
  if have curl; then
    http=$(curl -s -o /dev/null -m 10 -w '%{http_code} %{time_total}' https://www.google.com/generate_204 2>/dev/null)
  elif have wget; then
    wget -q -T 10 -O /dev/null https://www.google.com/generate_204 2>/dev/null && http="204 ?"
  fi
  code=${http% *}; htime=${http#* }

  if [ "$gl" -ge 100 ]; then issue WARN "router ($gw) nie odpowiada na ping (moze blokowac ICMP)"
  elif [ "$gl" -gt 0 ]; then issue WARN "utrata ${gl}% pakietow do routera (zaklocenia/slaby sygnal)"
  fi
  case "$gr" in -) ;; *) gt "$gr" 50 && issue WARN "wysokie opoznienie do routera (${gr} ms)" ;; esac
  case "$code" in 2*) code_ok=1 ;; *) code_ok=0 ;; esac
  if [ "$code_ok" -eq 0 ] && [ "$il" -ge 100 ]; then
    issue WARN "brak dostepu do Internetu"
  else
    [ "$il" -gt 0 ] && [ "$il" -lt 100 ] && issue WARN "utrata ${il}% pakietow do Internetu"
    [ "$dns" -eq 0 ] && issue WARN "nie dziala rozwiazywanie nazw DNS"
    [ "$code_ok" -eq 0 ] && issue WARN "polaczenie HTTPS nieudane (kod ${code:-brak}, sprawdz date i godzine)"
  fi
  finish "SIEC" "Router, Internet, DNS i HTTPS dzialaja" \
    "interfejs: ${ifc:-?} | router $gw: strata ${gl}%, ${gr} ms | 1.1.1.1: strata ${il}%, ${ir} ms | DNS: $([ "$dns" -eq 1 ] && echo OK || echo BLAD) | HTTPS: ${code:-brak} (${htime:-?}s)"
}

# ===================================================================== USB ===
test_usb() {
  local usb n
  if have lsusb; then
    usb=$(lsusb 2>/dev/null | sed -E 's/^.*ID [0-9a-f]{4}:[0-9a-f]{4} *//' | grep -v -e 'Linux Foundation' -e '^$' | sort -u)
  else
    usb=$(cat /sys/bus/usb/devices/*/product 2>/dev/null | grep -vi 'host controller' | sort -u)
  fi
  n=$(printf '%s\n' "$usb" | count_lines)
  record INFO "USB" "Wykryto ${n} urzadzen USB" "$(printf '%s\n' "$usb" | head -n 8 | join_lines)"
}

# ============================================================== LOG JADRA ====
kcount() { grep -ciE "$1" "$KLOG" 2>/dev/null; }
ksample() { grep -iE "$1" "$KLOG" 2>/dev/null | tail -n 1 | sed -E 's/^.*kernel: //; s/^\[[ 0-9.]+\] //' | cut -c1-160; }

test_kernel_log() {
  step "Log jadra: bledy sprzetowe, dyskow, GPU, USB, przegrzanie..."
  if [ ! -s "$KLOG" ]; then
    record SKIP "LOG JADRA" "Brak dostepu do logu jadra" "dodaj uzytkownika do grupy adm/systemd-journal lub uruchom z -s"
    return
  fi
  local any=0 c re
  # MCE / bledy sprzetowe CPU i pamieci
  re='mce: \[Hardware Error\]|Machine check|Hardware Error|EDAC .*(CE|UE) '
  c=$(kcount "$re")
  if [ "$c" -gt 0 ]; then
    any=1
    if grep -qiE 'uncorrect|fatal|UE ' "$KLOG"; then
      record CRIT "MCE" "${c} bledow sprzetowych (w tym nienaprawialne)" "$(ksample "$re") - CPU/RAM/plyta"
    else
      record WARN "MCE" "${c} korygowanych bledow sprzetowych" "$(ksample "$re")"
    fi
  fi
  # PCIe AER
  re='AER: .*(Corrected|Uncorrected|Fatal)'
  c=$(kcount "$re")
  if [ "$c" -gt 0 ]; then
    any=1
    if grep -qiE 'AER: .*(Uncorrected|Fatal)' "$KLOG"; then
      record CRIT "PCIE" "${c} bledow magistrali PCIe (nienaprawialne)" "$(ksample "$re")"
    else
      record WARN "PCIE" "${c} korygowanych bledow PCIe" "$(ksample "$re") - czesto nieszkodliwe (ASPM), ale moga wskazywac zle styki"
    fi
  fi
  # Dyski i systemy plikow
  re='I/O error|blk_update_request|critical medium error|ata[0-9.]+: (exception|failed command|hard resetting|SError)|nvme.*(timeout|reset|I/O)|EXT4-fs error|EXT4-fs warning.*(error|corrupt)|BTRFS (error|critical|warning).*(corrupt|csum|error)|XFS.*(corruption|metadata I/O error)|Buffer I/O error'
  c=$(kcount "$re")
  if [ "$c" -gt 0 ]; then
    any=1
    if grep -qiE 'critical medium error|EXT4-fs error|BTRFS critical|XFS.*corruption|Buffer I/O error on dev (sd|nvme|mmcblk)' "$KLOG"; then
      record CRIT "DYSK (log)" "${c} bledow dysku/systemu plikow w tym rozruchu" "$(ksample "$re")"
    else
      record WARN "DYSK (log)" "${c} bledow I/O w tym rozruchu" "$(ksample "$re") - moze to byc wyjety pendrive/karta SD"
    fi
  fi
  # GPU
  re='GPU HANG|gpu hang|ring .* timeout|amdgpu.*(timeout|fault|GPU reset)|i915.*(GPU HANG|reset|error)|NVRM: Xid|nouveau.*(fault|error|timeout)'
  c=$(kcount "$re")
  [ "$c" -gt 0 ] && { any=1; record WARN "GPU (log)" "${c} zawieszen/bledow GPU w tym rozruchu" "$(ksample "$re")"; }
  # USB
  re='over-current|device descriptor read.*error|unable to enumerate USB device|usb .*(reset|disconnect).*error'
  c=$(kcount "$re")
  [ "$c" -gt 0 ] && { any=1; record WARN "USB (log)" "${c} bledow USB w tym rozruchu" "$(ksample "$re") - kabel, port lub zasilanie urzadzenia"; }
  # Przegrzanie
  re='temperature above threshold|cpu clock throttled|critical temperature reached|thermal.*(critical|shutdown)'
  c=$(kcount "$re")
  [ "$c" -gt 0 ] && { any=1; record WARN "TERMIKA (log)" "${c} zdarzen przegrzania w tym rozruchu" "$(ksample "$re")"; }
  # Brak pamieci
  re='Out of memory: Killed process|oom-kill:'
  c=$(kcount "$re")
  [ "$c" -gt 0 ] && { any=1; record WARN "OOM (log)" "Jadro zabijalo procesy z braku pamieci (${c})" "$(ksample "$re")"; }
  # Brakujacy firmware
  re='firmware: failed to load|Direct firmware load for .* failed'
  c=$(kcount "$re")
  [ "$c" -gt 0 ] && { any=1; record INFO "FIRMWARE" "Nie zaladowano ${c} plikow firmware" "$(ksample "$re") - zainstaluj linux-firmware, jesli urzadzenie nie dziala"; }

  [ "$any" -eq 0 ] && record OK "LOG JADRA" "Brak bledow sprzetowych w logu jadra" "zrodlo: $KLOG_SRC, biezacy rozruch"
}

# ============================================================== STABILNOSC ===
test_stability() {
  step "Stabilnosc: awarie jadra, zrzuty awarii, firmware..."
  local ps n_cd n_cr fw rc
  # pstore - zapisy awarii jadra (kernel panic/oops) z poprzednich rozruchow
  ps=$(ls /sys/fs/pstore 2>/dev/null; ls /var/lib/systemd/pstore 2>/dev/null)
  ps=$(printf '%s\n' "$ps" | grep -iE 'dmesg|panic|oops' | count_lines)
  if [ "$ps" -gt 0 ]; then
    record WARN "STABILNOSC" "Zapisane awarie jadra (pstore): ${ps}" "/sys/fs/pstore, /var/lib/systemd/pstore - czeste przyczyny: RAM, przegrzanie, sterowniki"
  else
    record OK "STABILNOSC" "Brak zapisanych awarii jadra" "pstore pusty"
  fi
  # Zrzuty awarii programow
  n_cd=""
  have coredumpctl && n_cd=$(coredumpctl list --since=-7d --no-legend --no-pager 2>/dev/null | count_lines)
  n_cr=$(find /var/crash -maxdepth 1 -name '*.crash' -mtime -30 2>/dev/null | count_lines)
  if isnum "$n_cd" && [ "$n_cd" -ge 10 ]; then
    record WARN "AWARIE APLIK." "${n_cd} awarii programow w 7 dni" "$(coredumpctl list --since=-7d --no-legend --no-pager 2>/dev/null | awk '{ print $NF }' | sort | uniq -c | sort -rn | head -n 3 | awk '{ printf "%s%s x%s", (n++ ? ", " : ""), $2, $1 }') - czeste losowe awarie moga oznaczac wadliwy RAM"
  elif [ "$n_cr" -gt 0 ]; then
    record INFO "AWARIE APLIK." "${n_cr} raportow awarii w /var/crash (30 dni)" "$(ls -t /var/crash/*.crash 2>/dev/null | head -n 3 | xargs -n1 basename 2>/dev/null | join_lines)"
  fi
  # Firmware (fwupd, tylko tryb pelny - wymaga sieci)
  if [ "$MODE" = "full" ] && have fwupdmgr; then
    note "fwupdmgr get-updates (moze potrwac)..."
    fw=$(timeout 60 fwupdmgr get-updates --no-unreported-check 2>&1); rc=$?
    case "$rc" in
      0) record WARN "FIRMWARE" "Dostepne aktualizacje firmware" "$(printf '%s\n' "$fw" | grep -iE 'New version|Version:|Update' | head -n 3 | sed 's/^[^A-Za-z]*//' | join_lines) | fwupdmgr update" ;;
      2) record OK "FIRMWARE" "Brak aktualizacji firmware (fwupd)" "fwupdmgr get-updates" ;;
      *) record SKIP "FIRMWARE" "Nie udalo sie sprawdzic firmware" "$(printf '%s\n' "$fw" | tail -n 1)" ;;
    esac
  fi
}

# ================================================================== RAPORT ===
badge() {
  case "$1" in
    OK)   printf '%s[  OK  ]%s' "$C_OK$C_BOLD" "$C_RESET" ;;
    WARN) printf '%s[UWAGA ]%s' "$C_WARN$C_BOLD" "$C_RESET" ;;
    CRIT) printf '%s[ KRYT ]%s' "$C_CRIT$C_BOLD" "$C_RESET" ;;
    INFO) printf '%s[ INFO ]%s' "$C_INFO" "$C_RESET" ;;
    *)    printf '%s[POMIN.]%s' "$C_DIM" "$C_RESET" ;;
  esac
}

print_table() {
  local i verdict
  printf '\n%sDIAGNOSTYKA LINUX%s  %s(v%s, tryb: %s%s%s, %s)%s\n' "$C_BOLD" "$C_RESET" "$C_DIM" \
    "$VERSION" "$MODE" "$([ "$INTERACTIVE" -eq 1 ] && echo ', interaktywny')" "$([ "$HAVE_ROOT" -eq 1 ] && echo ', sudo')" \
    "$(date '+%Y-%m-%d %H:%M')" "$C_RESET"
  printf '%s\n' "------------------------------------------------------------------------------------------"
  i=0
  while [ "$i" -lt "$N" ]; do
    printf '%-14s %s %s\n' "${R_COMP[$i]}" "$(badge "${R_LVL[$i]}")" "${R_SUM[$i]}"
    [ -n "${R_DET[$i]}" ] && printf '%-14s %s%s%s\n' "" "$C_DIM" "${R_DET[$i]}" "$C_RESET"
    i=$((i + 1))
  done
  printf '%s\n' "------------------------------------------------------------------------------------------"
  printf 'Podsumowanie: %s%d OK%s, %s%d uwag%s, %s%d krytycznych%s, %d info, %d pominietych\n' \
    "$C_OK" "$CNT_OK" "$C_RESET" "$C_WARN" "$CNT_WARN" "$C_RESET" "$C_CRIT" "$CNT_CRIT" "$C_RESET" "$CNT_INFO" "$CNT_SKIP"
  case "$EXIT_CODE" in
    0) verdict="${C_OK}${C_BOLD}WYNIK: system i sprzet sprawne${C_RESET}" ;;
    1) verdict="${C_WARN}${C_BOLD}WYNIK: dziala, sa uwagi do sprawdzenia${C_RESET}" ;;
    *) verdict="${C_CRIT}${C_BOLD}WYNIK: wykryto powazne problemy${C_RESET}" ;;
  esac
  printf '%s\n' "$verdict"
  printf '%sPelny test RAM: memtest86+ z menu GRUB. Test powierzchni dysku: sudo smartctl -t long /dev/<dysk>.%s\n\n' "$C_DIM" "$C_RESET"
}

jesc() { printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' | tr -d '\000-\037'; }

print_json() {
  local i
  printf '{\n  "version": "%s",\n  "mode": "%s",\n  "model": "%s",\n  "os": "%s",\n  "kernel": "%s",\n  "cpu": "%s",\n  "exit_code": %d,\n  "checks": [\n' \
    "$VERSION" "$MODE" "$(jesc "$MODEL")" "$(jesc "$OS_NAME")" "$(jesc "$KERNEL")" "$(jesc "$CPU_MODEL")" "$EXIT_CODE"
  i=0
  while [ "$i" -lt "$N" ]; do
    [ "$i" -gt 0 ] && printf ',\n'
    printf '    {"component": "%s", "status": "%s", "summary": "%s", "detail": "%s"}' \
      "$(jesc "${R_COMP[$i]}")" "${R_LVL[$i]}" "$(jesc "${R_SUM[$i]}")" "$(jesc "${R_DET[$i]}")"
    i=$((i + 1))
  done
  printf '\n  ]\n}\n'
}

save_report() {
  local f s_reset=$C_RESET s_bold=$C_BOLD s_dim=$C_DIM s_ok=$C_OK s_warn=$C_WARN s_crit=$C_CRIT s_info=$C_INFO
  f="$HOME/linux_hwtest_$(date +%Y%m%d_%H%M%S).txt"
  C_RESET=""; C_BOLD=""; C_DIM=""; C_OK=""; C_WARN=""; C_CRIT=""; C_INFO=""
  print_table > "$f" 2>/dev/null && REPORT_FILE=$f
  C_RESET=$s_reset; C_BOLD=$s_bold; C_DIM=$s_dim; C_OK=$s_ok; C_WARN=$s_warn; C_CRIT=$s_crit; C_INFO=$s_info
}

# ==================================================================== MAIN ===
main() {
  local t0
  t0=$(date +%s)
  setup_sudo
  # Nie pozwol usnac komputerowi w trakcie testow
  if have systemd-inhibit; then
    systemd-inhibit --what=idle:sleep --who=linux_hwtest --why="diagnostyka sprzetu" sleep 86400 >/dev/null 2>&1 &
    BG_PIDS="$BG_PIDS $!"
  fi

  detect_system
  test_os                 # przed obciazeniem - wiarygodne obciazenie systemu
  test_battery
  test_storage
  test_cpu
  test_ram
  test_disk_io
  test_gpu_display
  test_audio
  test_camera
  test_input
  test_bluetooth
  test_wifi
  test_network
  test_usb
  test_kernel_log
  test_stability

  step "Gotowe w $(( $(date +%s) - t0 ))s."
  if [ "$JSON_OUTPUT" -eq 1 ]; then
    print_json
  else
    print_table
  fi
  if [ "$SAVE_REPORT" -eq 1 ]; then
    save_report
    [ -n "${REPORT_FILE:-}" ] && printf 'Raport zapisano: %s\n' "$REPORT_FILE" >&2
  fi
  exit "$EXIT_CODE"
}

main
