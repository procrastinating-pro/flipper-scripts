#!/bin/bash
# Raporty o Macu do pliku:
#   system i sprzet (system_profiler bez numerow seryjnych), dyski i SMART,
#   bateria i zasilanie, programy (aplikacje, Homebrew), autostart, procesy,
#   siec, historia aktualizacji, zabezpieczenia, bledy z dziennika, raporty
#   awarii programow i jadra (panic).
# Wszystko trafia do folderu Raport-<komputer>-<data> na pulpicie i do ZIP-a
# obok. Niczego nie zmienia i niczego nie wysyla.
# Dziala z /bin/bash 3.2 z macOS. Haslo sudo jest opcjonalne.
set -u
echo "== Raporty: macOS $(sw_vers -productVersion) ($(uname -m)) =="
t0=$(date +%s)
host=$(scutil --get LocalHostName 2>/dev/null || hostname -s)
nazwa="Raport-$host-$(date +%Y%m%d-%H%M)"
pulpit="$HOME/Desktop"
[ -d "$pulpit" ] || pulpit=$HOME
dir="$pulpit/$nazwa"
mkdir -p "$dir" || { echo "BLAD: nie udalo sie utworzyc $dir"; exit 1; }
echo "Folder: $dir"
spis="$dir/00-spis.txt"
: > "$spis.tmp"
bledy=0

pytaj() {
  printf '%s [t/N]: ' "$1"
  read -r odp || return 1
  case "$odp" in [tTyY]*) return 0 ;; esac
  return 1
}

echo
echo "Czesc raportow (elementy dzialajace w tle, raporty awarii systemu) wymaga hasla administratora."
sudo_ok=0
if pytaj "Podac haslo (sudo)?"; then sudo -v && sudo_ok=1; fi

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
naglowek() {
  echo; echo "=============================================================================="
  echo "$*"; echo "=============================================================================="
}
uruchom() { naglowek "$*"; "$@" 2>&1; return 0; }

r_system() {
  echo "Raport utworzony: $(date '+%Y-%m-%d %H:%M')"
  uruchom sw_vers
  uruchom uname -a
  uruchom uptime
  # -detailLevel mini pomija numery seryjne i dane osobowe
  uruchom system_profiler -detailLevel mini SPHardwareDataType SPSoftwareDataType SPMemoryDataType \
    SPDisplaysDataType SPAudioDataType SPUSBDataType SPThunderboltDataType SPBluetoothDataType SPCameraDataType
  return 0
}
r_dyski() {
  uruchom diskutil list
  uruchom diskutil apfs list
  uruchom df -h
  for d in $(diskutil list physical 2>/dev/null | awk '/^\/dev\/disk/ { print $1 }'); do
    naglowek "diskutil info $d"
    diskutil info "$d" 2>&1 | grep -vE 'Disk / Partition UUID|Volume UUID'
  done
  uruchom system_profiler -detailLevel mini SPStorageDataType SPNVMeDataType SPSerialATADataType
  if command -v smartctl >/dev/null; then
    for d in $(diskutil list physical 2>/dev/null | awk '/^\/dev\/disk/ { print $1 }'); do
      naglowek "smartctl -a $d"; smartctl -a "$d" 2>&1 | grep -vE '^Serial Number'
    done
  fi
  return 0
}
r_zasilanie() {
  uruchom pmset -g batt
  uruchom pmset -g
  uruchom system_profiler -detailLevel mini SPPowerDataType
  naglowek "Blokady uspienia (pmset -g assertions)"; pmset -g assertions 2>&1 | head -60
  naglowek "Historia uspienia i wybudzen (ostatnie 80)"; pmset -g log 2>/dev/null | grep -E ' (Sleep|Wake|DarkWake|Shutdown) ' | tail -n 80
  return 0
}
r_programy() {
  uruchom system_profiler -detailLevel mini SPApplicationsDataType
  for b in /opt/homebrew/bin/brew /usr/local/bin/brew; do
    [ -x "$b" ] && { uruchom "$b" list --versions; uruchom "$b" list --cask --versions; break; }
  done
  return 0
}
r_autostart() {
  for k in "$HOME/Library/LaunchAgents" /Library/LaunchAgents /Library/LaunchDaemons; do
    naglowek "$k"; ls -la "$k" 2>&1
  done
  naglowek "Rozszerzenia systemowe (systemextensionsctl list)"; systemextensionsctl list 2>&1
  naglowek "Rozszerzenia jadra spoza Apple (kmutil showloaded)"; kmutil showloaded --list-only 2>/dev/null | grep -v com.apple
  return 0
}
r_autostart_sudo() {
  naglowek "Elementy logowania i w tle (sfltool dumpbtm)"
  sudo sfltool dumpbtm 2>&1 | grep -vE '^[[:space:]]*$' | head -n 600
  return 0
}
r_procesy() {
  naglowek "Procesy - 30 najwiekszych (pamiec)"; ps -Ao pid,user,%cpu,%mem,rss,etime,comm -m | head -31
  naglowek "Procesy - 15 najbardziej obciazajacych procesor"; ps -Ao pid,user,%cpu,%mem,comm -r | head -16
  uruchom vm_stat
  uruchom memory_pressure -Q
  naglowek "Uslugi uzytkownika spoza Apple (launchctl list)"; launchctl list 2>/dev/null | grep -v com.apple
  return 0
}
r_siec() {
  uruchom networksetup -listallnetworkservices
  uruchom networksetup -listallhardwareports
  uruchom ifconfig
  uruchom netstat -rn
  uruchom scutil --dns
  uruchom scutil --proxy
  naglowek "/etc/hosts"; cat /etc/hosts 2>&1
  uruchom system_profiler -detailLevel mini SPAirPortDataType SPNetworkDataType
  return 0
}
r_aktualizacje() {
  uruchom softwareupdate --history
  naglowek "Historia instalacji (system_profiler SPInstallHistoryDataType, ostatnie 400 linii)"
  system_profiler SPInstallHistoryDataType 2>&1 | tail -n 400
  return 0
}
r_zabezpieczenia() {
  uruchom csrutil status
  uruchom spctl --status
  uruchom fdesetup status
  uruchom /usr/libexec/ApplicationFirewall/socketfilterfw --getglobalstate
  uruchom /usr/libexec/ApplicationFirewall/socketfilterfw --getstealthmode
  naglowek "XProtect"
  for p in /Library/Apple/System/Library/CoreServices/XProtect.bundle /System/Library/CoreServices/XProtect.bundle; do
    [ -d "$p" ] && defaults read "$p/Contents/Info" CFBundleShortVersionString 2>/dev/null && break
  done
  uruchom profiles status -type enrollment
  return 0
}
r_dziennik() {
  naglowek "Bledy krytyczne (fault) z 24 godzin"
  log show --last 24h --style compact --predicate 'messageType == fault' 2>/dev/null | tail -n 1500
  naglowek "Bledy (error) z ostatniej godziny"
  log show --last 1h --style compact --predicate 'messageType == error' 2>/dev/null | tail -n 1500
  naglowek "Wylaczenia systemu z przyczyna (ostatnie 7 dni)"
  log show --last 7d --style compact --predicate 'eventMessage CONTAINS "Previous shutdown cause"' 2>/dev/null | tail -n 30
  return 0
}
r_awarie() {
  local cel="$dir/awarie" lista
  mkdir -p "$cel"
  lista=$(for k in "$HOME/Library/Logs/DiagnosticReports" /Library/Logs/DiagnosticReports; do
      [ -d "$k" ] && find "$k" -maxdepth 2 -type f \( -name '*.ips' -o -name '*.crash' -o -name '*.panic' -o -name '*.diag' \) -mtime -14 2>/dev/null
    done | while IFS= read -r f; do stat -f '%m|%Sm|%N' -t '%Y-%m-%d %H:%M' "$f"; done | sort -rn)
  naglowek "Raporty awarii z 14 dni: $(printf '%s' "$lista" | grep -c . ) (30 najnowszych skopiowano do folderu awarie/)"
  printf '%s\n' "$lista" | cut -d'|' -f2- | tr '|' ' ' | head -n 200
  printf '%s\n' "$lista" | head -n 30 | cut -d'|' -f3- | while IFS= read -r f; do
    [ -n "$f" ] && cp -p "$f" "$cel/" 2>/dev/null
  done
  return 0
}

echo
echo "-> Zbieranie raportow (zwykle 2-5 minut, najdluzej lista aplikacji i dziennik)"
raport 01-system.txt "System i sprzet" r_system
raport 02-dyski.txt "Dyski i woluminy" r_dyski
raport 03-zasilanie.txt "Bateria i zasilanie" r_zasilanie
raport 04-programy.txt "Aplikacje i Homebrew" r_programy
raport 05-autostart.txt "Autostart i rozszerzenia" r_autostart
raport 05-autostart-tlo.txt "Elementy w tle (sfltool)" -s r_autostart_sudo
raport 06-procesy.txt "Procesy i pamiec" r_procesy
raport 07-siec.txt "Siec" r_siec
raport 08-aktualizacje.txt "Historia aktualizacji" r_aktualizacje
raport 09-zabezpieczenia.txt "Zabezpieczenia" r_zabezpieczenia
raport 10-dziennik.txt "Bledy z dziennika systemu" r_dziennik
raport 11-awarie.txt "Raporty awarii (+ folder awarie/)" r_awarie

{
  echo "Raport komputera $host - $(date '+%Y-%m-%d %H:%M')"
  echo "System: macOS $(sw_vers -productVersion) ($(uname -m))"
  echo "sudo: $([ "$sudo_ok" -eq 1 ] && echo tak || echo nie)"
  echo
  echo "UWAGA: raport zawiera dane o tym komputerze i uzytkowniku (nazwy, adresy sieciowe, sieci Wi-Fi,"
  echo "aplikacje, dzienniki). Wysylaj go tylko osobie, ktorej ufasz."
  echo
  echo "Plik                           Zawartosc"
  echo "------------------------------------------------------------------------------"
  cat "$spis.tmp"
} > "$spis"
rm -f "$spis.tmp"

echo
echo "-> Pakowanie do ZIP"
if ditto -c -k --keepParent "$dir" "$dir.zip" 2>/dev/null; then
  echo "   $dir.zip ($(du -h "$dir.zip" | cut -f1 | tr -d ' '))"
  open -R "$dir.zip" 2>/dev/null
else
  echo "BLAD: nie udalo sie spakowac - wyslij caly folder"
  bledy=$((bledy+1))
fi

echo
echo "UWAGA: raport zawiera dane o komputerze i uzytkowniku (adresy sieciowe, sieci Wi-Fi, aplikacje,"
echo "       dzienniki). Wysylaj go tylko osobie, ktorej ufasz."
echo "Czas: $(( $(date +%s) - t0 )) s"
if [ "$bledy" -eq 0 ]; then echo "== Gotowe: raport zapisany =="; else echo "== Gotowe, czesc raportow z bledami: $bledy (patrz 00-spis.txt) =="; fi
exit 0
