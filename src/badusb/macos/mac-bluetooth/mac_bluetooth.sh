#!/bin/bash
# Reset Bluetooth macOS:
#   stan Bluetooth i podlaczone urzadzenia, restart uslugi bluetoothd,
#   wylaczenie i wlaczenie (blueutil - instalacja po potwierdzeniu); usuniecie
#   jednego urzadzenia i pelny reset (usuwa wszystkie parowania) tylko po
#   potwierdzeniu.
# Dziala z /bin/bash 3.2 z macOS. Prosi o haslo sudo.
set -u
pytaj() {
  printf '%s [t/N]: ' "$1"
  read -r odp || return 1
  case "$odp" in [tTyY]*) return 0 ;; esac
  return 1
}
brew=""
znajdz_brew() {
  local b
  brew=""
  for b in "$(command -v brew 2>/dev/null)" /opt/homebrew/bin/brew /usr/local/bin/brew; do
    if [ -n "$b" ] && [ -x "$b" ]; then brew=$b; PATH="$(dirname "$b"):$PATH"; return 0; fi
  done
  return 1
}
znajdz_brew
# wymagaj KOMENDA FORMULA "do czego" - instalacja przez Homebrew po potwierdzeniu
# (gdy nie ma Homebrew, najpierw proponuje jego instalacje)
wymagaj() {
  command -v "$1" >/dev/null && return 0
  echo "   Brak programu $1 ($3)."
  if [ -z "$brew" ]; then
    echo "   Instaluje sie go przez Homebrew (menedzer programow, brew.sh), ktorego tu nie ma."
    pytaj "   Zainstalowac Homebrew (oficjalny instalator, zapyta o haslo; kilka minut)?" || return 1
    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)" || return 1
    znajdz_brew || return 1
  fi
  pytaj "   Zainstalowac $2 przez Homebrew?" || return 1
  "$brew" install "$2" && command -v "$1" >/dev/null
}
echo "== Reset Bluetooth: macOS $(sw_vers -productVersion) ($(uname -m)) =="
restart=0

stan() {
  system_profiler SPBluetoothDataType 2>/dev/null | awk '
    /State:/ && !s { sub(/^ +/, ""); print "   " $0; s = 1 }
    /Chipset:|Firmware Version:/ { sub(/^ +/, ""); print "   " $0 }
    /^ +Connected:$/ { sekcja = "polaczone" } /^ +Not Connected:$/ { sekcja = "niepolaczone" }
    /^          [^ ].*:$/ && sekcja != "" { n = $0; sub(/^ +/, "", n); sub(/:$/, "", n); print "     " sekcja ": " n }'
}

echo
echo "-> Stan Bluetooth"
stan

echo
echo "Haslo: wpisz haslo swojego konta (administratora)"
sudo -v || { echo "BLAD: bez sudo reset nie jest mozliwy"; exit 1; }

echo
echo "-> Restart uslugi Bluetooth (polaczenia zerwa sie na kilka sekund)"
sudo pkill bluetoothd 2>/dev/null && echo "   bluetoothd zrestartowany (macOS uruchamia go sam)"
sleep 4

echo
if wymagaj blueutil blueutil "wylaczanie, wlaczanie i usuwanie urzadzen Bluetooth z terminala"; then
  echo "-> Wylaczenie i wlaczenie Bluetooth"
  blueutil --power 0; sleep 3; blueutil --power 1; sleep 3
  echo "   Bluetooth: $( [ "$(blueutil --power)" = 1 ] && echo wlaczony || echo WYLACZONY )"

  echo
  echo "-> Sparowane urzadzenia"
  lista=$(blueutil --paired 2>/dev/null)
  if [ -z "$lista" ]; then
    echo "   brak"
  else
    printf '%s\n' "$lista" | awk -F', ' '{
      adr = $1; sub(/^address: /, "", adr); n = ""; c = ""
      for (i = 2; i <= NF; i++) { if ($i ~ /^name: /) { n = $i; sub(/^name: /, "", n) } if ($i ~ /connected/) c = $i }
      printf "   %d) %s  %s  (%s)\n", NR, adr, n, c }'
    echo
    echo "Urzadzenie, ktore nie chce sie polaczyc, czesto pomaga usunac i sparowac od nowa."
    printf 'Numer urzadzenia do usuniecia (Enter = zadne): '
    read -r nr || nr=""
    case "$nr" in
      ''|*[!0-9]*) ;;
      *)
        adr=$(printf '%s\n' "$lista" | sed -n "${nr}p" | sed -E 's/^address: ([^,]+),.*/\1/')
        if [ -n "$adr" ] && pytaj "   Usunac urzadzenie $adr?"; then
          blueutil --unpair "$adr" && echo "   usuniete - wlacz parowanie na urzadzeniu i dodaj je w Ustawieniach > Bluetooth"
        fi ;;
    esac
  fi
else
  echo "Bez blueutil: wylacz i wlacz Bluetooth w Centrum sterowania; urzadzenie usuniesz w Ustawieniach > Bluetooth (i)."
fi

echo
echo "Pelny reset usuwa WSZYSTKIE sparowane urzadzenia (klawiatury, myszy, sluchawki) i wymaga restartu."
echo "UWAGA: jesli uzywasz klawiatury lub myszy Bluetooth bez kabla, po restarcie trzeba je sparowac od nowa."
if pytaj "Wykonac pelny reset Bluetooth?"; then
  sudo rm -f /Library/Preferences/com.apple.Bluetooth.plist 2>/dev/null
  rm -f "$HOME"/Library/Preferences/ByHost/com.apple.Bluetooth.*.plist 2>/dev/null
  sudo pkill bluetoothd 2>/dev/null
  echo "   konfiguracja Bluetooth usunieta"
  restart=1
fi

echo
echo "-> Stan po resecie"
stan
echo
echo "== Gotowe =="
echo "Sluchawki polaczone, ale bez dzwieku: reset-dzwieku-mac.txt."
if [ "$restart" -eq 1 ]; then pytaj "Uruchomic ponownie teraz (zalecane po pelnym resecie)?" && sudo shutdown -r now; fi
