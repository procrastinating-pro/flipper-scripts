#!/bin/bash
# =============================================================================
#  mac_hwtest.sh - diagnostyka i testy podzespolow Maca (macOS 11+)
#
#  Najpierw wykrywa sprzet (system_profiler -json, ioreg, diskutil), potem
#  uruchamia testy dopasowane do tego, co znalazl:
#    CPU      - obciazenie wszystkich watkow + weryfikacja wynikow obliczen,
#               wykrywanie throttlingu (spadek wydajnosci, pmset therm)
#    RAM      - stan modulow (Intel), presja pamieci, test wzorcow zapisu/odczytu
#    DYSKI    - SMART (diskutil / smartctl jesli jest), test zapisu+odczytu
#               z pominieciem cache (F_NOCACHE) i weryfikacja danych
#    BATERIA  - kondycja, cykle, temperatura, balans ogniw, bledy permanentne
#    GPU/EKRAN, AUDIO, KAMERA, KLAWIATURA/GLADZIK, BLUETOOTH, WI-FI, SIEC,
#    USB/THUNDERBOLT, STABILNOSC (kernel panic, przyczyny wylaczen)
#
#  Nie wymaga sudo. Kompatybilny z /bin/bash 3.2 dostarczanym z macOS.
#  Kody wyjscia: 0 = wszystko OK, 1 = ostrzezenia, 2 = bledy krytyczne
# =============================================================================

VERSION="2.0"
MODE="standard"
INTERACTIVE=0
JSON_OUTPUT=0
NO_COLOR=0
SAVE_REPORT=1

usage() {
  cat <<'USAGE'
Uzycie: mac_hwtest.sh [opcje]
  -q, --quick        szybki test (~30 s): krotki stres CPU, maly test RAM/dysku
  -f, --full         pelny test (~5 min): 2 min stresu CPU, wieksze testy
                     RAM/dysku, weryfikacja woluminu, analiza przyczyn wylaczen
  -i, --interactive  testy z udzialem uzytkownika: glosnik, ekran (martwe
                     piksele), kamera, klawiatura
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
    --json)           JSON_OUTPUT=1 ;;
    --no-color)       NO_COLOR=1 ;;
    --no-report)      SAVE_REPORT=0 ;;
    -h|--help)        usage; exit 0 ;;
    *) printf 'Nieznana opcja: %s\n\n' "$1" >&2; usage >&2; exit 64 ;;
  esac
  shift
done

if [ "$(uname -s)" != "Darwin" ] && [ -z "${HWTEST_FORCE:-}" ]; then
  echo "Ten skrypt dziala tylko na macOS." >&2
  exit 64
fi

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
TMPD=$(mktemp -d "${TMPDIR:-/tmp}/mac_hwtest.XXXXXX") || exit 1
DISK_FILE="$HOME/.mac_hwtest_io.$$"
BG_PIDS=""
SCREEN_DIRTY=0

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

# ------------------------------------------------- system_profiler (JSON) ---
# system_profiler w trybie tekstowym jest tlumaczony na jezyk systemu, dlatego
# uzywamy -json (klucze zawsze po angielsku) splaszczonego do "sciezka<TAB>wartosc".
HAVE_PERL=0; have perl && HAVE_PERL=1
HAVE_PERL_JSON=0
[ "$HAVE_PERL" -eq 1 ] && perl -MJSON::PP -e 1 2>/dev/null && HAVE_PERL_JSON=1

cat > "$TMPD/flat.js" <<'JXA'
ObjC.import('Foundation');
function run(argv) {
  try {
    var s = $.NSString.stringWithContentsOfFileEncodingError(argv[0], $.NSUTF8StringEncoding, null);
    var data = JSON.parse(ObjC.unwrap(s));
  } catch (e) { return ''; }
  var out = [];
  function walk(p, v) {
    if (v !== null && typeof v === 'object') {
      var k = Object.keys(v);
      for (var i = 0; i < k.length; i++) walk(p === '' ? k[i] : p + '.' + k[i], v[k[i]]);
    } else {
      out.push(p + '\t' + String(v).replace(/[\t\r\n]/g, ' '));
    }
  }
  walk('', data);
  return out.join('\n');
}
JXA

flatten_json() {
  [ -s "$1" ] || return 1
  if [ "$HAVE_PERL_JSON" -eq 1 ]; then
    perl -MJSON::PP -e '
      local $/; open(my $f, "<", $ARGV[0]) or exit 1; my $d = eval { decode_json(<$f>) } or exit 1;
      sub w { my ($p, $v) = @_;
        if (ref $v eq "HASH")     { w(($p eq "" ? $_ : "$p.$_"), $v->{$_}) for sort keys %$v }
        elsif (ref $v eq "ARRAY") { w(($p eq "" ? $_ : "$p.$_"), $v->[$_]) for 0 .. $#$v }
        else { $v = "" unless defined $v; $v = "$v"; $v =~ s/[\t\r\n]/ /g; print "$p\t$v\n" } }
      w("", $d);' "$1"
  else
    osascript -l JavaScript "$TMPD/flat.js" "$1" 2>/dev/null
  fi
}

SP_TYPES="SPHardwareDataType SPDisplaysDataType SPAudioDataType SPCameraDataType
SPBluetoothDataType SPAirPortDataType SPPowerDataType SPMemoryDataType
SPUSBDataType SPUSBHostDataType SPThunderboltDataType"

load_profiles() {
  local t pids=""
  for t in $SP_TYPES; do
    (
      system_profiler -json -timeout 60 "$t" > "$TMPD/$t.json" 2>/dev/null
      flatten_json "$TMPD/$t.json" > "$TMPD/$t.flat" 2>/dev/null
    ) &
    pids="$pids $!"
  done
  # shellcheck disable=SC2086
  wait $pids 2>/dev/null
}

# jv TYP REGEX   -> pierwsza wartosc, ktorej sciezka pasuje do REGEX (ERE; kropka jako [.])
jv()    { awk -F'\t' -v re="$2" '$1 ~ re { print $2; exit }' "$TMPD/$1.flat" 2>/dev/null; }
jall()  { awk -F'\t' -v re="$2" '$1 ~ re { print $2 }'       "$TMPD/$1.flat" 2>/dev/null; }
jkeys() { awk -F'\t' -v re="$2" '$1 ~ re { print $1 }'       "$TMPD/$1.flat" 2>/dev/null; }
jhas()  { [ -s "$TMPD/$1.flat" ]; }
re_esc() { printf '%s' "$1" | sed 's/[.]/[.]/g'; }
# Nazwy (_name) obiektow, ktore maja klucz pasujacy do REGEX
jnames_with() {
  local k p
  for k in $(jkeys "$1" "$2"); do
    p=${k%.*}
    jv "$1" "^$(re_esc "$p")[.]_name\$"
  done
}
pretty() {
  printf '%s' "$1" | sed -e 's/^spdisplays_//' -e 's/^spairport_//' -e 's/^attrib_//' \
                         -e 's/^sppower_//' -e 's/^spmemory_//' -e 's/_/ /g'
}
join_lines() { awk 'NF { printf "%s%s", (n++ ? ", " : ""), $0 } END { print "" }'; }

# ======================================================== WYKRYWANIE SPRZETU =
detect_system() {
  step "Wykrywanie sprzetu (system_profiler, ioreg, diskutil)..."
  load_profiles

  MODEL_NAME=$(jv SPHardwareDataType '[.]machine_name$')
  MODEL_ID=$(jv SPHardwareDataType '[.]machine_model$')
  [ -z "$MODEL_ID" ] && MODEL_ID=$(sysctl -n hw.model 2>/dev/null)
  [ -z "$MODEL_NAME" ] && MODEL_NAME="Mac"
  CHIP=$(jv SPHardwareDataType '[.]chip_type$')
  [ -z "$CHIP" ] && CHIP=$(jv SPHardwareDataType '[.]cpu_type$')
  [ -z "$CHIP" ] && CHIP=$(sysctl -n machdep.cpu.brand_string 2>/dev/null)

  IS_AS=0
  if [ "$(uname -m)" = "arm64" ] || [ "$(sysctl -n sysctl.proc_translated 2>/dev/null)" = "1" ]; then
    IS_AS=1
  fi
  NCPU=$(sysctl -n hw.logicalcpu 2>/dev/null); isnum "$NCPU" || NCPU=1
  PCORES=$(sysctl -n hw.perflevel0.logicalcpu 2>/dev/null)
  ECORES=$(sysctl -n hw.perflevel1.logicalcpu 2>/dev/null)
  MEM_MB=$(( $(sysctl -n hw.memsize 2>/dev/null || echo 0) / 1048576 ))
  OS_VER=$(sw_vers -productVersion 2>/dev/null)
  OS_BUILD=$(sw_vers -buildVersion 2>/dev/null)

  BAT_IO=$(ioreg -rn AppleSmartBattery 2>/dev/null)
  HAS_BATTERY=0
  printf '%s\n' "$BAT_IO" | grep -q '"BatteryInstalled" = Yes' && HAS_BATTERY=1
  IS_LAPTOP=0
  case "$MODEL_NAME" in *MacBook*) IS_LAPTOP=1 ;; esac
  [ "$HAS_BATTERY" -eq 1 ] && IS_LAPTOP=1
  # Maki z wbudowanym ekranem/glosnikami/kamera
  HAS_BUILTIN_AV=$IS_LAPTOP
  case "$MODEL_NAME" in *iMac*) HAS_BUILTIN_AV=1 ;; esac

  HID_NAMES=$(ioreg -r -c IOHIDDevice -k Product 2>/dev/null \
              | awk -F'= ' '/"Product" = / { gsub(/"/, "", $2); print $2 }' | sort -u)

  local boot up_s cores
  boot=$(sysctl -n kern.boottime 2>/dev/null | awk '{ gsub(/,/, ""); print $4 }')
  if isnum "$boot"; then
    up_s=$(( $(date +%s) - boot ))
    UPTIME="$((up_s / 86400))d $(((up_s % 86400) / 3600))h"
  else
    UPTIME="?"
  fi
  if isnum "$PCORES" && isnum "$ECORES"; then
    cores="${NCPU} rdzeni (${PCORES}P + ${ECORES}E)"
  else
    cores="${NCPU} watkow"
  fi
  record INFO "SYSTEM" "$MODEL_NAME ($MODEL_ID)" \
    "macOS $OS_VER ($OS_BUILD) | $CHIP | $cores | RAM $((MEM_MB / 1024)) GB | uptime $UPTIME"
}

# =================================================================== BATERIA =
bat() {
  printf '%s\n' "$BAT_IO" | awk -v k="\"$1\"" '
    { sub(/^[ \t|]+/, "") }
    index($0, k " = ") == 1 { sub(/^[^=]*= /, ""); gsub(/"/, ""); print; exit }'
}

test_battery() {
  if [ "$HAS_BATTERY" -eq 0 ]; then
    if [ "$IS_LAPTOP" -eq 1 ]; then
      record CRIT "BATERIA" "MacBook bez wykrytej baterii" "ioreg nie zwraca AppleSmartBattery / BatteryInstalled"
    fi
    return
  fi
  step "Bateria: kondycja, cykle, temperatura, ogniwa..."
  begin_check
  local design raw health apple_max cond cycles dcycles temp tc pf pct cells cmin cmax cdiff ext chg full watt det

  design=$(bat DesignCapacity)
  raw=$(bat AppleRawMaxCapacity)
  if ! isnum "$raw"; then raw=$(bat MaxCapacity); fi
  if isnum "$raw" && [ "$raw" -le 100 ]; then raw=$(bat NominalChargeCapacity); fi
  health=""
  if isnum "$design" && isnum "$raw" && [ "$design" -gt 0 ]; then
    health=$(( raw * 100 / design ))
  fi
  apple_max=$(jv SPPowerDataType 'maximum_capacity$' | tr -dc '0-9')
  cond=$(jv SPPowerDataType 'sppower_battery_health$')
  cycles=$(bat CycleCount)
  dcycles=$(bat DesignCycleCount9C); isnum "$dcycles" || dcycles=1000
  temp=$(bat Temperature)
  pf=$(bat PermanentFailureStatus)
  pct=$(pmset -g batt 2>/dev/null | grep -oE '[0-9]+%' | head -n 1 | tr -d '%')
  ext=$(bat ExternalConnected); chg=$(bat IsCharging); full=$(bat FullyCharged)

  # Kondycja: preferuj wartosc Apple (macOS 12+), inaczej wyliczona z ioreg
  local hval=${apple_max:-$health}
  if isnum "$hval"; then
    if   [ "$hval" -lt 60 ]; then issue CRIT "kondycja ${hval}% - bateria do wymiany"
    elif [ "$hval" -lt 80 ]; then issue WARN "kondycja ${hval}% (ponizej progu serwisowego 80%)"
    fi
  fi
  case "$cond" in
    *[Ss]ervice*|*[Pp]oor*|*[Cc]heck*|*[Ff]air*) issue WARN "macOS: $(pretty "$cond")" ;;
    *[Rr]eplace*|*[Ff]ail*)                      issue CRIT "macOS: $(pretty "$cond")" ;;
  esac
  if isnum "$cycles" && [ "$cycles" -ge "$dcycles" ]; then
    issue WARN "przekroczona projektowa liczba cykli ($cycles/$dcycles)"
  fi
  if isnum "$pf" && [ "$pf" -ne 0 ]; then
    issue CRIT "kontroler baterii zglasza blad permanentny (PermanentFailureStatus=$pf)"
  fi
  tc=""
  if isnum "$temp"; then
    tc=$(awk -v t="$temp" 'BEGIN { printf "%.1f", (t > 1000 ? t / 100 : t) }')
    if   awk -v t="$tc" 'BEGIN { exit !(t >= 55) }'; then issue CRIT "temperatura baterii ${tc} C"
    elif awk -v t="$tc" 'BEGIN { exit !(t >= 45) }'; then issue WARN "podwyzszona temperatura baterii ${tc} C"
    fi
  fi
  # Balans napiecia ogniw (rozjechane ogniwa = zuzyta/uszkodzona bateria)
  cells=$(printf '%s\n' "$BAT_IO" | grep -oE '"CellVoltage" ?= ?\([0-9,]+\)' | head -n 1 | tr -dc '0-9,')
  cdiff=""
  if [ -n "$cells" ]; then
    cmin=$(printf '%s\n' "$cells" | tr ',' '\n' | awk 'NF && $1 > 0' | sort -n | head -n 1)
    cmax=$(printf '%s\n' "$cells" | tr ',' '\n' | awk 'NF && $1 > 0' | sort -n | tail -n 1)
    if isnum "$cmin" && isnum "$cmax"; then
      cdiff=$((cmax - cmin))
      if   [ "$cdiff" -ge 200 ]; then issue CRIT "duza roznica napiec ogniw (${cdiff} mV)"
      elif [ "$cdiff" -ge 100 ]; then issue WARN "nierowne napiecia ogniw (${cdiff} mV)"
      fi
    fi
  fi
  if isnum "$pct" && [ "$ext" != "Yes" ]; then
    if   [ "$pct" -lt 10 ]; then issue WARN "krytycznie niski poziom naladowania (${pct}%)"
    fi
  fi

  det="kondycja: ${hval:-?}%"
  [ -n "$health" ] && [ -n "$apple_max" ] && det="$det (pojemnosc ${raw}/${design} mAh = ${health}%)"
  [ -z "$apple_max" ] && isnum "$raw" && det="$det (${raw}/${design} mAh)"
  det="$det | cykle: ${cycles:-?}/${dcycles} | naladowanie: ${pct:-?}%"
  [ -n "$tc" ] && det="$det | temp: ${tc} C"
  [ -n "$cdiff" ] && det="$det | ogniwa: $(printf '%s' "$cells" | tr ',' '/') mV (roznica ${cdiff})"
  [ -n "$cond" ] && det="$det | stan macOS: $(pretty "$cond")"
  finish "BATERIA" "Bateria sprawna" "$det"

  # Zasilacz
  if [ "$ext" = "Yes" ]; then
    watt=$(pmset -g adapter 2>/dev/null | awk -F'= *' '/Wattage/ { print $2; exit }')
    local st="laduje"
    [ "$chg" != "Yes" ] && st="nie laduje"
    [ "$full" = "Yes" ] && st="naladowana"
    if [ "$chg" != "Yes" ] && [ "$full" != "Yes" ] && isnum "$pct" && [ "$pct" -lt 80 ]; then
      record WARN "ZASILACZ" "Podlaczony, ale bateria nie laduje sie przy ${pct}%" \
        "${watt:-?} | moze to byc zoptymalizowane ladowanie lub limit ladowania; jesli nie - sprawdz kabel/zasilacz/port"
    else
      record OK "ZASILACZ" "Podlaczony, ${st}" "moc zasilacza: ${watt:-brak danych}"
    fi
  fi
}

# ================================================================ TERMIKA ====
read_thermal() {
  local t
  t=$(pmset -g therm 2>/dev/null)
  THERM_LIMIT=$(printf '%s\n' "$t" | awk -F'=' '/CPU_Speed_Limit/ { gsub(/[^0-9]/, "", $2); print $2; exit }')
  THERM_WARN=$(printf '%s\n' "$t" | grep -i 'warning level' | grep -vi 'no .*has been recorded' \
               | head -n 1 | sed 's/^[[:space:]]*//')
}

# ====================================================================== CPU ==
CPU_EXPECT_MD5="7f614da9329cd3aebf59b91aadc30bf0"   # md5 z 64 MiB zer

cpu_worker() { # id polowa koniec
  local a=0 b=0 e=0 h now
  while :; do
    now=$(date +%s)
    [ "$now" -ge "$3" ] && break
    h=$(dd if=/dev/zero bs=1048576 count=64 2>/dev/null | md5 -q 2>/dev/null)
    [ "$h" = "$CPU_EXPECT_MD5" ] || e=$((e + 1))
    if [ "$now" -lt "$2" ]; then a=$((a + 1)); else b=$((b + 1)); fi
  done
  echo "$a $b $e" > "$TMPD/cpu.$1"
}

test_cpu() {
  step "CPU: obciazenie ${NCPU} watkow przez ${CPU_SECS}s z weryfikacja wynikow..."
  if ! have md5; then record SKIP "CPU" "Brak narzedzia md5 - test pominiety" ""; return; fi
  local h
  h=$(dd if=/dev/zero bs=1048576 count=64 2>/dev/null | md5 -q 2>/dev/null)
  if [ "$h" != "$CPU_EXPECT_MD5" ]; then
    record CRIT "CPU" "Bledny wynik obliczen juz w tescie wstepnym" "oczekiwano $CPU_EXPECT_MD5, otrzymano ${h:-nic}"
    return
  fi
  read_thermal
  local warn0=$THERM_WARN start end mid i pids=""
  start=$(date +%s); end=$((start + CPU_SECS)); mid=$((start + CPU_SECS / 2))
  i=0
  while [ "$i" -lt "$NCPU" ]; do
    cpu_worker "$i" "$mid" "$end" &
    pids="$pids $!"
    i=$((i + 1))
  done
  BG_PIDS="$BG_PIDS $pids"
  progress_wait "$end" "CPU"
  # shellcheck disable=SC2086
  wait $pids 2>/dev/null
  read_thermal

  local a=0 b=0 e=0 missing=0 x y z total mbs drop dtxt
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

  begin_check
  [ "$e" -gt 0 ]       && issue CRIT "$e blednych wynikow obliczen pod obciazeniem (niestabilny CPU/RAM)"
  [ "$missing" -gt 0 ] && issue CRIT "$missing watkow testowych nie zakonczylo pracy"
  [ "$total" -eq 0 ]   && issue CRIT "nie wykonano zadnej iteracji testu"
  if   [ "$drop" -ge 50 ]; then issue WARN "wydajnosc spadla o ${drop}% w trakcie testu (silny throttling - sprawdz chlodzenie/wentylator)"
  elif [ "$drop" -ge 30 ]; then issue WARN "wydajnosc spadla o ${drop}% w trakcie testu (throttling termiczny)"
  fi
  if isnum "$THERM_LIMIT" && [ "$THERM_LIMIT" -lt 100 ]; then
    if [ "$THERM_LIMIT" -lt 50 ]; then issue CRIT "macOS ogranicza CPU do ${THERM_LIMIT}% (przegrzanie)"
    else issue WARN "macOS ogranicza CPU do ${THERM_LIMIT}% (temperatura)"
    fi
  fi
  [ -n "$THERM_WARN" ] && [ "$THERM_WARN" != "$warn0" ] && issue WARN "ostrzezenie termiczne: $THERM_WARN"

  if [ "$drop" -ge 0 ]; then dtxt="-${drop}%"; else dtxt="+$((-drop))%"; fi
  finish "CPU" "Obliczenia poprawne i stabilne pod pelnym obciazeniem" \
    "${NCPU} watkow x ${CPU_SECS}s, ${total} iteracji, bledy: ${e}, przepustowosc ~${mbs} MB/s, wydajnosc 2. polowy testu: ${dtxt}, limit CPU: ${THERM_LIMIT:-100}%"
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
  step "RAM: stan modulow, presja pamieci, test wzorcow..."
  local free_pct swap_mb rtype bad det

  # Stan pamieci (obciazenie systemu - nie usterka sprzetowa)
  free_pct=$(memory_pressure 2>/dev/null | awk -F': *' '/free percentage/ { gsub(/[^0-9]/, "", $2); print $2; exit }')
  swap_mb=$(sysctl -n vm.swapusage 2>/dev/null | awk '{ for (i = 1; i <= NF; i++) if ($i == "used") { v = $(i + 2);
            m = 1; if (v ~ /G$/) m = 1024; gsub(/[MG]/, "", v); printf "%d", v * m; exit } }')
  begin_check
  if isnum "$free_pct"; then
    if   [ "$free_pct" -lt 10 ]; then issue CRIT "krytyczna presja pamieci (wolne ${free_pct}%)"
    elif [ "$free_pct" -lt 20 ]; then issue WARN "wysoka presja pamieci (wolne ${free_pct}%)"
    fi
  fi
  if isnum "$swap_mb"; then
    if   [ "$swap_mb" -gt 8192 ]; then issue WARN "bardzo duze uzycie SWAP (${swap_mb} MB)"
    elif [ "$swap_mb" -gt 2048 ]; then issue WARN "podwyzszone uzycie SWAP (${swap_mb} MB)"
    fi
  fi
  finish "PAMIEC" "Obciazenie pamieci w normie" "wolna pamiec: ${free_pct:-?}% | SWAP: ${swap_mb:-?} MB | RAM: $((MEM_MB / 1024)) GB"

  # Moduly (Intel - status kazdego banku)
  rtype=$(jv SPMemoryDataType 'dimm_type$')
  bad=$(awk -F'\t' '$1 ~ /dimm_status$/ && tolower($2) !~ /ok|empty/ { print $2 }' \
        "$TMPD/SPMemoryDataType.flat" 2>/dev/null | head -n 1)

  # Test wzorcow
  begin_check
  [ -n "$bad" ] && issue CRIT "modul pamieci zglasza status: $(pretty "$bad")"
  if [ "$HAVE_PERL" -eq 0 ]; then
    record SKIP "RAM" "Brak perl - test wzorcow pominiety" "typ: ${rtype:-?}"
    return
  fi
  local size=$RAM_CAP_MB lim out err secs speed
  lim=$((MEM_MB / 8)); [ "$lim" -lt "$size" ] && size=$lim
  if isnum "$free_pct"; then
    lim=$((MEM_MB * free_pct / 100 / 3)); [ "$lim" -lt "$size" ] && size=$lim
  fi
  [ "$size" -lt 64 ] && size=64
  note "test wzorcow 0x00/0xFF/0xAA/0x55/sekwencja/losowy + negacje na ${size} MB"
  out=$(perl -e "$RAM_PL" "$size" 2>&1 | tail -n 1)
  err=$(printf '%s' "$out" | awk '{ print $1 }'); secs=$(printf '%s' "$out" | awk '{ print $2 }')
  if ! isnum "$err"; then
    record WARN "RAM" "Test wzorcow nie wykonal sie poprawnie" "$out"
    return
  fi
  speed=$(awk -v m="$size" -v s="$secs" 'BEGIN { if (s > 0) printf "%d", m * 24 / s; else print "?" }')
  [ "$err" -gt 0 ] && issue CRIT "wykryto $err uszkodzonych blokow 1 MB w tescie wzorcow"
  det="${size} MB x 12 wzorcow, bledy: ${err}, ${secs}s (~${speed} MB/s) | typ: ${rtype:-?}"
  [ "$IS_AS" -eq 1 ] && det="$det | pamiec zintegrowana z ukladem (test obejmuje fragment przydzielony przez system)"
  finish "RAM" "Zapis/odczyt wzorcow bez bledow" "$det"
}

# ==================================================================== DYSKI ==
dk() { printf '%s\n' "$DK_INFO" | awk -v k="$1" '{ sub(/^[ \t]+/, "") } index($0, k ":") == 1 { sub(/^[^:]*: */, ""); print; exit }'; }

test_storage() {
  step "Dyski: wykrywanie nosnikow i SMART..."
  local d name smart loc ssd size proto sm pu me spare spth cw hres realloc pend det n=0
  for d in $(diskutil list physical 2>/dev/null | awk '/^\/dev\/disk[0-9]+/ { print $1 }'); do
    DK_INFO=$(diskutil info "$d" 2>/dev/null)
    proto=$(dk "Protocol")
    [ "$proto" = "Disk Image" ] && continue
    n=$((n + 1))
    name=$(dk "Device / Media Name"); smart=$(dk "SMART Status"); loc=$(dk "Device Location")
    ssd=$(dk "Solid State"); size=$(dk "Disk Size" | sed 's/ (.*//')
    begin_check
    case "$smart" in
      Verified) ;;
      Failing)  issue CRIT "SMART: Failing - dysk moze wkrotce ulec awarii, zrob kopie zapasowa!" ;;
      "Not Supported"|"") L=INFO ;;
      *)        issue WARN "SMART: $smart" ;;
    esac
    det="${name:-?}, ${size:-?}, ${proto:-?}, ${loc:-?}, SSD: ${ssd:-?}, SMART: ${smart:-brak}"

    # smartctl (Homebrew smartmontools) - szczegolowe dane, jesli zainstalowany
    if have smartctl; then
      sm=$(smartctl -a "$d" 2>/dev/null)
      hres=$(printf '%s\n' "$sm" | awk -F': *' '/self-assessment test result/ { print $2; exit }')
      pu=$(printf '%s\n' "$sm" | awk -F': *' '/^Percentage Used/ { gsub(/[^0-9]/, "", $2); print $2; exit }')
      me=$(printf '%s\n' "$sm" | awk -F': *' '/^Media and Data Integrity Errors/ { gsub(/[^0-9]/, "", $2); print $2; exit }')
      spare=$(printf '%s\n' "$sm" | awk -F': *' '/^Available Spare:/ { gsub(/[^0-9]/, "", $2); print $2; exit }')
      spth=$(printf '%s\n' "$sm" | awk -F': *' '/^Available Spare Threshold/ { gsub(/[^0-9]/, "", $2); print $2; exit }')
      cw=$(printf '%s\n' "$sm" | awk -F': *' '/^Critical Warning/ { print $2; exit }')
      realloc=$(printf '%s\n' "$sm" | awk '/Reallocated_Sector_Ct/ { print $NF; exit }')
      pend=$(printf '%s\n' "$sm" | awk '/Current_Pending_Sector/ { print $NF; exit }')
      case "$hres" in FAILED*) issue CRIT "smartctl: test samooceny FAILED" ;; esac
      if isnum "$pu"; then
        if   [ "$pu" -ge 100 ]; then issue CRIT "zuzycie SSD ${pu}% (przekroczona trwalosc)"
        elif [ "$pu" -ge 80 ];  then issue WARN "zuzycie SSD ${pu}%"
        fi
        det="$det | zuzycie: ${pu}%"
      fi
      if isnum "$me" && [ "$me" -gt 0 ]; then issue WARN "$me bledow integralnosci danych nosnika"; fi
      if isnum "$spare" && isnum "$spth" && [ "$spare" -le "$spth" ]; then issue CRIT "rezerwa SSD ${spare}% <= prog ${spth}%"; fi
      case "$cw" in ""|0x00|0) ;; *) issue CRIT "NVMe Critical Warning: $cw" ;; esac
      if isnum "$realloc" && [ "$realloc" -gt 0 ]; then issue WARN "$realloc realokowanych sektorow"; fi
      if isnum "$pend" && [ "$pend" -gt 0 ]; then issue CRIT "$pend sektorow oczekujacych na realokacje"; fi
      [ -n "$me" ] && det="$det | bledy nosnika: $me"
    fi
    if [ "$L" = "INFO" ] && [ -z "$ISS" ]; then
      record INFO "DYSK ${d#/dev/}" "Brak danych SMART (typowe dla dyskow USB)" "$det"
    else
      finish "DYSK ${d#/dev/}" "Nosnik sprawny (SMART: Verified)" "$det"
    fi
  done
  [ "$n" -eq 0 ] && record WARN "DYSKI" "Nie wykryto zadnego dysku fizycznego" "diskutil list physical nie zwrocil wynikow"

  # Wolne miejsce
  local used free
  used=$(df -P / 2>/dev/null | awk 'NR == 2 { gsub(/%/, "", $5); print $5 }')
  local avail_g
  avail_g=$(df -g "$HOME" 2>/dev/null | awk 'NR == 2 { print $4 }')
  if isnum "$used"; then
    free=$((100 - used))
    if   [ "$free" -lt 10 ]; then record CRIT "MIEJSCE" "Krytycznie malo wolnego miejsca" "wolne: ${free}% (${avail_g:-?} GB)"
    elif [ "$free" -lt 20 ]; then record WARN "MIEJSCE" "Malo wolnego miejsca" "wolne: ${free}% (${avail_g:-?} GB)"
    else record OK "MIEJSCE" "Ilosc wolnego miejsca prawidlowa" "wolne: ${free}% (${avail_g:-?} GB)"
    fi
  fi
}

DISK_PL='
use strict; use Fcntl; use Time::HiRes qw(time);
my ($file, $mb) = @ARGV; my $B = 1048576; my $mac = ($^O eq "darwin");
srand(4242);
my $base = pack("N*", map { int(rand(4294967296)) } 1 .. $B / 4);
sub blk { my $i = shift; my $b = $base;
  substr($b, 0, 16) = pack("NNNN", $i, (~$i) & 0xffffffff, ($i * 2654435761) & 0xffffffff, 0xC0FFEE); $b }
sysopen(my $fh, $file, O_WRONLY | O_CREAT | O_TRUNC, 0600) or die "open: $!\n";
fcntl($fh, 48, 1) if $mac;   # F_NOCACHE - omijaj cache systemu
my $t0 = time;
for my $i (0 .. $mb - 1) { my $w = syswrite($fh, blk($i)); die "zapis bloku $i: $!\n" unless defined $w && $w == $B; }
if ($mac) { fcntl($fh, 51, 0) or die "F_FULLFSYNC: $!\n"; }  # wymus zapis na nosnik
close($fh) or die "close: $!\n";
my $tw = time - $t0;
sysopen($fh, $file, O_RDONLY) or die "open: $!\n";
fcntl($fh, 48, 1) if $mac;
my $err = 0; $t0 = time;
for my $i (0 .. $mb - 1) {
  my $buf = ""; my $r = sysread($fh, $buf, $B);
  die "odczyt bloku $i: $!\n" unless defined $r;
  $err++ if $r != $B || $buf ne blk($i);
}
close $fh; my $tr = time - $t0;
printf "%d %.0f %.0f\n", $err, $mb / ($tw || 0.001), $mb / ($tr || 0.001);
'

test_disk_io() {
  local mb=$DISK_MB avail out err wr rd lvl
  if [ "$HAVE_PERL" -eq 0 ]; then
    record SKIP "DYSK I/O" "Brak perl - test zapisu/odczytu pominiety" ""
    return
  fi
  avail=$(df -m "$HOME" 2>/dev/null | awk 'NR == 2 { print $4 }')
  if isnum "$avail"; then
    if [ "$avail" -lt $((mb + 4096)) ]; then mb=$(( (avail - 4096) / 2 )); fi
    if [ "$mb" -lt 64 ]; then
      record SKIP "DYSK I/O" "Za malo miejsca na test zapisu" "wolne: ${avail} MB"
      return
    fi
  fi
  step "Dysk: zapis ${mb} MB z pominieciem cache, odczyt i weryfikacja danych..."
  out=$(perl -e "$DISK_PL" "$DISK_FILE" "$mb" 2>&1 | tail -n 1)
  rm -f "$DISK_FILE"
  err=$(printf '%s' "$out" | awk '{ print $1 }')
  wr=$(printf '%s' "$out" | awk '{ print $2 }'); rd=$(printf '%s' "$out" | awk '{ print $3 }')
  if ! isnum "$err"; then
    lvl=WARN
    case "$out" in *"Input/output"*|*"I/O"*) lvl=CRIT ;; esac
    record "$lvl" "DYSK I/O" "Test zapisu/odczytu przerwany bledem" "$out"
    return
  fi
  begin_check
  [ "$err" -gt 0 ] && issue CRIT "$err blokow odczytanych z bledem - dane uszkodzone!"
  local root_ssd
  root_ssd=$(diskutil info / 2>/dev/null | awk -F': *' '/Solid State/ { print $2; exit }')
  if [ "$root_ssd" = "Yes" ] && isnum "$wr" && isnum "$rd"; then
    [ "$wr" -lt 100 ] && issue WARN "bardzo wolny zapis na SSD (${wr} MB/s)"
    [ "$rd" -lt 150 ] && issue WARN "bardzo wolny odczyt z SSD (${rd} MB/s)"
  fi
  finish "DYSK I/O" "Zapis i odczyt poprawny, dane zgodne" \
    "${mb} MB, zapis ~${wr} MB/s, odczyt ~${rd} MB/s, bledne bloki: ${err} (predkosci orientacyjne)"
}

test_volume_verify() {
  step "Dysk: weryfikacja struktury woluminu / (diskutil verifyVolume)..."
  local out rc
  out=$(diskutil verifyVolume / 2>&1); rc=$?
  if [ "$rc" -eq 0 ]; then
    record OK "WOLUMIN" "Struktura systemu plikow poprawna" "$(printf '%s\n' "$out" | tail -n 1)"
  elif printf '%s' "$out" | grep -qi -e 'permission' -e 'root' -e 'not permitted'; then
    record SKIP "WOLUMIN" "Weryfikacja wymaga uprawnien administratora" "uruchom: sudo diskutil verifyVolume /"
  else
    record CRIT "WOLUMIN" "Wykryto bledy systemu plikow" "$(printf '%s\n' "$out" | tail -n 2 | tr '\n' ' ')"
  fi
}

# =============================================================== GPU / EKRAN =
test_gpu_display() {
  step "GPU i ekrany..."
  if ! jhas SPDisplaysDataType; then
    record WARN "GPU" "Brak danych o karcie graficznej" "system_profiler SPDisplaysDataType nie zwrocil danych"
    return
  fi
  local k p model cores vram metal n_disp=0 internal=0 name res main conn dtype
  for k in $(jkeys SPDisplaysDataType '^SPDisplaysDataType[.][0-9]+[.]sppci_model$'); do
    p=$(re_esc "${k%.*}")
    model=$(jv SPDisplaysDataType "^$p[.]sppci_model\$")
    cores=$(jv SPDisplaysDataType "^$p[.]sppci_cores\$")
    vram=$(jv SPDisplaysDataType "^$p[.]_?spdisplays_vram(_shared)?\$")
    metal=$(jv SPDisplaysDataType "^$p[.]spdisplays_(mtlgpufamilysupport|metal|metalfamily)\$")
    if [ -z "$metal" ]; then
      record WARN "GPU" "$model - brak wsparcia Metal" "macOS nie raportuje obslugi Metal: mozliwy problem ze sterownikiem lub GPU"
    else
      record OK "GPU" "$model rozpoznany, Metal aktywny" \
        "${cores:+rdzenie GPU: $cores | }${vram:+VRAM: $vram | }Metal: $(pretty "$metal")"
    fi
  done
  for k in $(jkeys SPDisplaysDataType 'spdisplays_ndrvs[.][0-9]+[.]_name$'); do
    p=$(re_esc "${k%.*}")
    n_disp=$((n_disp + 1))
    name=$(jv SPDisplaysDataType "^$p[.]_name\$")
    res=$(jv SPDisplaysDataType "^$p[.]_?spdisplays_resolution\$")
    [ -z "$res" ] && res=$(jv SPDisplaysDataType "^$p[.]_spdisplays_pixels\$")
    conn=$(jv SPDisplaysDataType "^$p[.]spdisplays_connection_type\$")
    dtype=$(jv SPDisplaysDataType "^$p[.]spdisplays_display_type\$")
    main=$(jv SPDisplaysDataType "^$p[.]spdisplays_main\$")
    case "$conn$dtype" in *internal*|*built*) internal=1 ;; esac
    record OK "EKRAN" "$name: ${res:-?}" \
      "polaczenie: $(pretty "${conn:-?}")${dtype:+ | typ: $(pretty "$dtype")}${main:+ | glowny: $(pretty "$main")}"
  done
  if [ "$HAS_BUILTIN_AV" -eq 1 ] && [ "$internal" -eq 0 ]; then
    record WARN "EKRAN" "Nie wykryto aktywnego wbudowanego ekranu" "klapa zamknieta? jesli nie - mozliwa usterka matrycy/tasmy"
  fi
  [ "$n_disp" -eq 0 ] && [ "$HAS_BUILTIN_AV" -eq 0 ] && \
    record INFO "EKRAN" "Brak podlaczonych monitorow" "praca bez monitora (headless)"
  [ "$INTERACTIVE" -eq 1 ] && [ "$n_disp" -gt 0 ] && test_display_interactive
}

test_display_interactive() {
  ask "Test ekranu (martwe piksele): wyswietle 6 pelnych kolorow. Najpierw powieksz okno Terminala na caly ekran (Ctrl+Cmd+F). Zaczynamy?"
  [ $? -eq 0 ] || { record SKIP "EKRAN test" "Test martwych pikseli pominiety" ""; return; }
  local size rows cols c line r
  size=$(stty size </dev/tty 2>/dev/null); rows=${size% *}; cols=${size#* }
  isnum "$rows" || rows=50; isnum "$cols" || cols=200
  line=$(printf '%*s' "$cols" "")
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
  step "Audio: urzadzenia wejscia/wyjscia..."
  local outs ins
  outs=$(jnames_with SPAudioDataType 'coreaudio_device_output$' | sort -u | join_lines)
  ins=$(jnames_with SPAudioDataType 'coreaudio_device_input$' | sort -u | join_lines)
  if [ -z "$outs" ]; then
    if [ "$HAS_BUILTIN_AV" -eq 1 ]; then
      record CRIT "AUDIO" "Nie wykryto zadnego urzadzenia wyjsciowego (glosniki)" "wejscia: ${ins:-brak}"
    else
      record INFO "AUDIO" "Brak urzadzen wyjsciowych audio" "wejscia: ${ins:-brak}"
    fi
    return
  fi
  if [ "$HAS_BUILTIN_AV" -eq 1 ] && [ -z "$ins" ]; then
    record WARN "AUDIO" "Nie wykryto mikrofonu" "wyjscia: $outs"
  else
    record OK "AUDIO" "Urzadzenia audio wykryte" "wyjscia: $outs | wejscia: ${ins:-brak}"
  fi

  [ "$INTERACTIVE" -eq 1 ] || return
  ask "Test glosnika: odtworze dzwiek na domyslnym wyjsciu (glosnosc 50%). Zaczynamy?"
  [ $? -eq 0 ] || { record SKIP "AUDIO test" "Test glosnika pominiety" ""; return; }
  local vol muted snd
  vol=$(osascript -e 'output volume of (get volume settings)' 2>/dev/null)
  muted=$(osascript -e 'output muted of (get volume settings)' 2>/dev/null)
  osascript -e 'set volume output volume 50 without output muted' 2>/dev/null
  for snd in Glass Ping Submarine; do
    [ -f "/System/Library/Sounds/$snd.aiff" ] && afplay "/System/Library/Sounds/$snd.aiff" 2>/dev/null
  done
  have say && say "Test glosnika" 2>/dev/null
  isnum "$vol" && osascript -e "set volume output volume $vol" 2>/dev/null
  [ "$muted" = "true" ] && osascript -e 'set volume with output muted' 2>/dev/null
  ask "Czy slyszales wyraznie 3 dzwieki i komunikat, bez trzaskow i znieksztalcen?"
  case $? in
    0) record OK   "AUDIO test" "Glosnik dziala poprawnie" "potwierdzone przez uzytkownika" ;;
    1) record CRIT "AUDIO test" "Brak dzwieku lub znieksztalcenia" "sprawdz wyjscie w Ustawieniach > Dzwiek; jesli poprawne - usterka glosnika" ;;
    *) record SKIP "AUDIO test" "Brak odpowiedzi" "" ;;
  esac
}

# =================================================================== KAMERA ==
test_camera() {
  local cams
  cams=$(jall SPCameraDataType '^SPCameraDataType[.][0-9]+[.]_name$' | join_lines)
  if [ -z "$cams" ]; then
    [ "$HAS_BUILTIN_AV" -eq 1 ] && record WARN "KAMERA" "Nie wykryto wbudowanej kamery" "system_profiler SPCameraDataType jest pusty"
    return
  fi
  record OK "KAMERA" "Kamera wykryta" "$cams"
  [ "$INTERACTIVE" -eq 1 ] || return
  ask "Test kamery: otworze Photo Booth. Zaczynamy?"
  [ $? -eq 0 ] || { record SKIP "KAMERA test" "Test obrazu pominiety" ""; return; }
  open -a "Photo Booth" 2>/dev/null
  ask "Czy obraz z kamery jest widoczny i ostry, a zielona dioda przy kamerze swieci?"
  case $? in
    0) record OK   "KAMERA test" "Obraz z kamery poprawny" "potwierdzone przez uzytkownika" ;;
    1) record CRIT "KAMERA test" "Brak obrazu lub obraz wadliwy" "sprawdz uprawnienia kamery; jesli w porzadku - usterka kamery/tasmy" ;;
    *) record SKIP "KAMERA test" "Brak odpowiedzi" "" ;;
  esac
  osascript -e 'quit app "Photo Booth"' 2>/dev/null
}

# ======================================================= KLAWIATURA/GLADZIK ==
test_input() {
  local kb tp
  kb=$(printf '%s\n' "$HID_NAMES" | grep -i 'keyboard' | join_lines)
  tp=$(printf '%s\n' "$HID_NAMES" | grep -iE 'trackpad|mouse' | join_lines)
  if [ "$IS_LAPTOP" -eq 1 ]; then
    if printf '%s' "$kb" | grep -qi 'internal'; then
      record OK "KLAWIATURA" "Wbudowana klawiatura wykryta" "$kb"
    else
      record WARN "KLAWIATURA" "Nie wykryto wbudowanej klawiatury" "urzadzenia HID: ${kb:-brak}"
    fi
    if printf '%s' "$tp" | grep -qi 'trackpad'; then
      record OK "GLADZIK" "Gladzik wykryty" "$tp"
    else
      record WARN "GLADZIK" "Nie wykryto wbudowanego gladzika" "urzadzenia HID: ${tp:-brak}"
    fi
  else
    if [ -n "$kb" ]; then record OK "KLAWIATURA" "Klawiatura wykryta" "$kb"
    else record INFO "KLAWIATURA" "Nie wykryto klawiatury" ""
    fi
    [ -n "$tp" ] && record OK "MYSZ/GLADZIK" "Urzadzenie wskazujace wykryte" "$tp"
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

# ================================================================ BLUETOOTH ==
test_bluetooth() {
  if ! jhas SPBluetoothDataType; then
    record WARN "BLUETOOTH" "Nie wykryto kontrolera Bluetooth" "system_profiler SPBluetoothDataType jest pusty"
    return
  fi
  local state chip fw conn
  state=$(jv SPBluetoothDataType 'controller_state$')
  [ -z "$state" ] && state=$(jv SPBluetoothDataType 'general_power$')
  chip=$(jv SPBluetoothDataType 'controller_chipset$')
  [ -z "$chip" ] && chip=$(jv SPBluetoothDataType 'general_chipset$')
  fw=$(jv SPBluetoothDataType 'controller_firmwareVersion$')
  conn=$(jkeys SPBluetoothDataType 'device_connected[.][0-9]+[.]' \
         | sed -E 's/(device_connected[.][0-9]+)[.].*/\1/' | sort -u | wc -l | tr -d ' ')
  case "$state" in
    *on*|*On*)   record OK   "BLUETOOTH" "Kontroler dziala" "chipset: ${chip:-?}${fw:+, firmware: $fw} | polaczone urzadzenia: ${conn:-0}" ;;
    *off*|*Off*) record INFO "BLUETOOTH" "Kontroler wykryty, Bluetooth wylaczony" "chipset: ${chip:-?} - wlacz, aby przetestowac" ;;
    *)           record WARN "BLUETOOTH" "Nieznany stan kontrolera" "stan: ${state:-brak} | chipset: ${chip:-?}" ;;
  esac
}

# =================================================================== WI-FI ===
test_wifi() {
  local ports dev power status card fw sn sig noise snr phy ch rate det
  ports=$(networksetup -listallhardwareports 2>/dev/null)
  dev=$(printf '%s\n' "$ports" | awk '/Hardware Port: (Wi-Fi|AirPort)/ { getline; print $2; exit }')
  if [ -z "$dev" ]; then
    record WARN "WI-FI" "Nie wykryto karty Wi-Fi" "brak portu Wi-Fi w networksetup"
    return
  fi
  power=$(networksetup -getairportpower "$dev" 2>/dev/null | awk '{ print $NF }')
  status=$(jv SPAirPortDataType 'spairport_status_information$')
  card=$(jv SPAirPortDataType 'spairport_wireless_card_type$')
  fw=$(jv SPAirPortDataType 'spairport_wireless_firmware_version$')
  sn=$(jv SPAirPortDataType 'spairport_current_network_information[.]spairport_signal_noise$')
  phy=$(jv SPAirPortDataType 'spairport_current_network_information[.]spairport_network_phymode$')
  ch=$(jv SPAirPortDataType 'spairport_current_network_information[.]spairport_network_channel$')
  rate=$(jv SPAirPortDataType 'spairport_current_network_information[.]spairport_network_rate$')
  det="$dev | karta: ${card:-?}"
  if [ "$power" != "On" ]; then
    record INFO "WI-FI" "Karta wykryta, Wi-Fi wylaczone" "$det - wlacz, aby przetestowac"
    return
  fi
  case "$status" in
    *connected*) ;;
    *) record INFO "WI-FI" "Karta dziala, brak polaczenia z siecia" "$det | stan: $(pretty "${status:-?}")"; return ;;
  esac
  begin_check
  sig=$(printf '%s' "$sn" | awk '{ print $1 }'); noise=$(printf '%s' "$sn" | awk '{ print $4 }')
  if printf '%s' "$sig" | grep -qE '^-[0-9]+$'; then
    if   [ "$sig" -lt -75 ]; then issue WARN "bardzo slaby sygnal (${sig} dBm)"
    elif [ "$sig" -lt -67 ]; then issue WARN "slaby sygnal (${sig} dBm)"
    fi
    if printf '%s' "$noise" | grep -qE '^-[0-9]+$'; then
      snr=$((sig - noise))
      [ "$snr" -lt 20 ] && issue WARN "niski stosunek sygnal/szum (SNR ${snr} dB)"
    fi
  fi
  det="$det | sygnal/szum: ${sn:-?}${snr:+ (SNR $snr dB)} | $(pretty "${phy:-?}"), kanal ${ch:-?}, ${rate:-?} Mb/s${fw:+ | fw: $fw}"
  finish "WI-FI" "Polaczono, sygnal dobry" "$det"
}

# ==================================================================== SIEC ===
pingstat() { # host -> "strata% srednie_ms"
  ping -c 4 -t 8 "$1" 2>/dev/null | awk '
    /packet loss/ { for (i = 1; i <= NF; i++) if ($i ~ /%$/) { gsub(/%/, "", $i); l = $i } }
    /round-trip|rtt/ { split($4, a, "/"); r = a[2] }
    END { printf "%d %s\n", (l == "" ? 100 : l), (r == "" ? "-" : r) }'
}

test_network() {
  step "Siec: router, Internet, DNS, HTTPS..."
  local gw ifc g gl gr il ir dns http code htime ports p dev st media
  # Ethernet - aktywne porty przewodowe
  ports=$(networksetup -listallhardwareports 2>/dev/null)
  for dev in $(printf '%s\n' "$ports" | awk '/Hardware Port:/ { p = $0 } /^Device:/ { if (p !~ /Wi-Fi|AirPort|Bluetooth|Bridge|iPhone|VPN/) print $2 }'); do
    st=$(ifconfig "$dev" 2>/dev/null | awk '/status:/ { print $2 }')
    [ "$st" = "active" ] || continue
    p=$(printf '%s\n' "$ports" | grep -B1 "Device: $dev\$" | awk -F': ' '/Hardware Port/ { print $2 }')
    media=$(ifconfig "$dev" 2>/dev/null | awk -F': ' '/media:/ { print $2 }')
    record OK "ETHERNET" "${p:-$dev}: polaczenie aktywne" "$dev | $media"
  done

  gw=$(route -n get default 2>/dev/null | awk '/gateway:/ { print $2; exit }')
  ifc=$(route -n get default 2>/dev/null | awk '/interface:/ { print $2; exit }')
  if [ -z "$gw" ]; then
    record WARN "SIEC" "Brak polaczenia sieciowego (brak bramy domyslnej)" "testy Internetu pominiete"
    return
  fi
  begin_check
  g=$(pingstat "$gw"); gl=${g% *}; gr=${g#* }
  g=$(pingstat 1.1.1.1); il=${g% *}; ir=${g#* }
  dns=0; dscacheutil -q host -a name www.apple.com 2>/dev/null | grep -q '^ip' && dns=1
  http=$(curl -s -o /dev/null -m 10 -w '%{http_code} %{time_total}' \
         https://www.apple.com/library/test/success.html 2>/dev/null)
  code=${http% *}; htime=${http#* }

  if [ "$gl" -ge 100 ]; then issue WARN "router ($gw) nie odpowiada na ping (moze blokowac ICMP)"
  elif [ "$gl" -gt 0 ]; then issue WARN "utrata ${gl}% pakietow do routera (zaklocenia/slaby sygnal)"
  fi
  case "$gr" in -) ;; *) awk -v r="$gr" 'BEGIN { exit !(r > 50) }' && issue WARN "wysokie opoznienie do routera (${gr} ms)" ;; esac
  if [ "$code" != "200" ] && [ "$il" -ge 100 ]; then
    issue WARN "brak dostepu do Internetu"
  else
    [ "$il" -gt 0 ] && [ "$il" -lt 100 ] && issue WARN "utrata ${il}% pakietow do Internetu"
    [ "$dns" -eq 0 ] && issue WARN "nie dziala rozwiazywanie nazw DNS"
    [ "$code" != "200" ] && issue WARN "polaczenie HTTPS nieudane (kod ${code:-brak})"
  fi
  finish "SIEC" "Router, Internet, DNS i HTTPS dzialaja" \
    "interfejs: ${ifc:-?} | router $gw: strata ${gl}%, ${gr} ms | 1.1.1.1: strata ${il}%, ${ir} ms | DNS: $([ "$dns" -eq 1 ] && echo OK || echo BLAD) | HTTPS: ${code:-brak} (${htime:-?}s)"
}

# ============================================================ USB/THUNDERBOLT =
test_ports() {
  local usb src tb tbdev
  src=SPUSBHostDataType; jhas "$src" || src=SPUSBDataType
  usb=$(jall "$src" '_items[.][0-9]+[.]_name$' | sort -u)
  tb=$(jkeys SPThunderboltDataType '^SPThunderboltDataType[.][0-9]+[.]_name$' | wc -l | tr -d ' ')
  tbdev=$(jall SPThunderboltDataType '_items[.][0-9]+[.](_name|device_name_key)$' | sort -u | join_lines)
  local n
  n=$(printf '%s\n' "$usb" | awk 'NF' | wc -l | tr -d ' ')
  record INFO "USB" "Wykryto ${n} urzadzen USB" "$(printf '%s\n' "$usb" | head -n 6 | join_lines)"
  [ "$tb" -gt 0 ] && record INFO "THUNDERBOLT" "Kontrolery: ${tb}" "urzadzenia: ${tbdev:-brak}"
}

# ============================================================== STABILNOSC ===
test_stability() {
  step "Stabilnosc: kernel panic, przyczyny wylaczen..."
  local files n last
  files=$(find /Library/Logs/DiagnosticReports -maxdepth 2 -iname '*panic*' -mtime -30 2>/dev/null)
  n=$(printf '%s\n' "$files" | awk 'NF' | wc -l | tr -d ' ')
  last=""
  [ "$n" -gt 0 ] && last=$(printf '%s\n' "$files" | awk 'NF' | xargs ls -t 2>/dev/null | head -n 1 | xargs basename 2>/dev/null)
  if   [ "$n" -ge 3 ]; then record CRIT "STABILNOSC" "${n} awarii jadra (kernel panic) w 30 dni" "ostatnia: $last - czesta przyczyna: RAM, dysk, przegrzanie, peryferia"
  elif [ "$n" -ge 1 ]; then record WARN "STABILNOSC" "${n} awaria jadra (kernel panic) w 30 dni" "ostatnia: $last"
  else record OK "STABILNOSC" "Brak awarii jadra w ostatnich 30 dniach" "/Library/Logs/DiagnosticReports"
  fi

  [ "$MODE" = "full" ] || return
  note "analiza logow systemowych z 7 dni (moze potrwac ok. minuty)..."
  local codes bad="" c
  codes=$(log show --last 7d --style compact --predicate 'eventMessage CONTAINS "Previous shutdown cause"' 2>/dev/null \
          | grep -oE 'Previous shutdown cause: -?[0-9]+' | awk '{ print $NF }')
  for c in $codes; do
    case "$c" in
      5|3|-128) ;;                    # normalne / wymuszone przyciskiem / nieokreslone
      0) [ "$IS_LAPTOP" -eq 1 ] && bad="$bad $c(utrata zasilania)" ;;
      -3|-86) bad="$bad $c(przegrzanie)" ;;
      -60|-61|-62) bad="$bad $c(watchdog/zawieszenie)" ;;
      -74|-75|-78|-95|-104) bad="$bad $c(problem z bateria/zasilaniem)" ;;
      *) bad="$bad $c" ;;
    esac
  done
  if [ -n "$bad" ]; then
    record WARN "WYLACZENIA" "Nieprawidlowe przyczyny wylaczen w 7 dni" "kody:$bad"
  else
    record OK "WYLACZENIA" "Wylaczenia systemu prawidlowe (7 dni)" "kody: $(printf '%s' "$codes" | tr '\n' ' ')"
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
  printf '\n%sTEST PODZESPOLOW MACA%s  %s(v%s, tryb: %s%s, %s)%s\n' "$C_BOLD" "$C_RESET" "$C_DIM" \
    "$VERSION" "$MODE" "$([ "$INTERACTIVE" -eq 1 ] && echo ', interaktywny')" "$(date '+%Y-%m-%d %H:%M')" "$C_RESET"
  printf '%s\n' "------------------------------------------------------------------------------------------"
  i=0
  while [ "$i" -lt "$N" ]; do
    printf '%-12s %s %s\n' "${R_COMP[$i]}" "$(badge "${R_LVL[$i]}")" "${R_SUM[$i]}"
    [ -n "${R_DET[$i]}" ] && printf '%-12s %s%s%s\n' "" "$C_DIM" "${R_DET[$i]}" "$C_RESET"
    i=$((i + 1))
  done
  printf '%s\n' "------------------------------------------------------------------------------------------"
  printf 'Podsumowanie: %s%d OK%s, %s%d uwag%s, %s%d krytycznych%s, %d info, %d pominietych\n' \
    "$C_OK" "$CNT_OK" "$C_RESET" "$C_WARN" "$CNT_WARN" "$C_RESET" "$C_CRIT" "$CNT_CRIT" "$C_RESET" "$CNT_INFO" "$CNT_SKIP"
  case "$EXIT_CODE" in
    0) verdict="${C_OK}${C_BOLD}WYNIK: sprzet sprawny${C_RESET}" ;;
    1) verdict="${C_WARN}${C_BOLD}WYNIK: sprzet dziala, sa uwagi do sprawdzenia${C_RESET}" ;;
    *) verdict="${C_CRIT}${C_BOLD}WYNIK: wykryto powazne problemy${C_RESET}" ;;
  esac
  printf '%s\n' "$verdict"
  printf '%sGlebszy test (wentylatory, czujniki, plyta glowna): Apple Diagnostics -\n' "$C_DIM"
  printf 'Apple Silicon: przytrzymaj zasilanie przy starcie, potem Cmd+D; Intel: przytrzymaj D przy starcie.%s\n\n' "$C_RESET"
}

jesc() { printf '%s' "$1" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g' | tr -d '\000-\037'; }

print_json() {
  local i
  printf '{\n  "version": "%s",\n  "mode": "%s",\n  "model": "%s",\n  "model_id": "%s",\n  "chip": "%s",\n  "macos": "%s",\n  "exit_code": %d,\n  "checks": [\n' \
    "$VERSION" "$MODE" "$(jesc "$MODEL_NAME")" "$(jesc "$MODEL_ID")" "$(jesc "$CHIP")" "$(jesc "$OS_VER")" "$EXIT_CODE"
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
  f="$HOME/mac_hwtest_$(date +%Y%m%d_%H%M%S).txt"
  C_RESET=""; C_BOLD=""; C_DIM=""; C_OK=""; C_WARN=""; C_CRIT=""; C_INFO=""
  print_table > "$f" 2>/dev/null && REPORT_FILE=$f
  C_RESET=$s_reset; C_BOLD=$s_bold; C_DIM=$s_dim; C_OK=$s_ok; C_WARN=$s_warn; C_CRIT=$s_crit; C_INFO=$s_info
}

# ==================================================================== MAIN ===
main() {
  local t0
  t0=$(date +%s)
  # Nie pozwol usnac komputerowi/ekranowi w trakcie testow
  if have caffeinate; then caffeinate -dimsu -w $$ 2>/dev/null & BG_PIDS="$BG_PIDS $!"; fi

  detect_system
  test_battery            # przed obciazeniem - wiarygodna temperatura
  test_storage
  test_cpu
  test_ram
  test_disk_io
  [ "$MODE" = "full" ] && test_volume_verify
  test_gpu_display
  test_audio
  test_camera
  test_input
  test_bluetooth
  test_wifi
  test_network
  test_ports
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
