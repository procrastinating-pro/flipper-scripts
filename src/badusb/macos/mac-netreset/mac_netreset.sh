#!/bin/bash
# Reset sieci macOS:
#   test (brama, ping, DNS, internet) -> lekki reset (cache DNS, odnowienie
#   DHCP, wylaczenie i wlaczenie Wi-Fi) -> test; pelny reset (usuniecie
#   konfiguracji sieci z kopia na pulpicie, wymaga restartu) tylko po
#   potwierdzeniu.
# Dziala z /bin/bash 3.2 z macOS. Prosi o haslo sudo.
set -u
echo "== Reset sieci: macOS $(sw_vers -productVersion) =="
bledy=0
URL=http://captive.apple.com/hotspot-detect.html
HOST=captive.apple.com
SC=/Library/Preferences/SystemConfiguration

pytaj() {
  printf '%s [t/N]: ' "$1"
  read -r odp || return 1
  case "$odp" in [tTyY]*) return 0 ;; esac
  return 1
}
ok() { printf '   [OK] %s\n' "$*"; }
zle() { printf '   [--] %s\n' "$*"; }
moze() { printf '   [ ?] %s\n' "$*"; }

# Urzadzenie Wi-Fi (np. en0) z listy portow sprzetowych
wifi=$(networksetup -listallhardwareports 2>/dev/null | awk '/Hardware Port: (Wi-Fi|AirPort)/ { getline; print $2; exit }')

test_sieci() {
  local gw dev ip wynik=0 tresc
  gw=$(route -n get default 2>/dev/null | awk '/gateway:/ { print $2 }')
  dev=$(route -n get default 2>/dev/null | awk '/interface:/ { print $2 }')
  if [ -n "$gw" ]; then
    ip=$(ipconfig getifaddr "$dev" 2>/dev/null)
    ok "polaczenie: $dev, adres ${ip:-brak}, brama $gw"
    case "$ip" in 169.254.*) zle "adres 169.254.x.x - brak odpowiedzi serwera DHCP" ;; esac
    if ping -c 2 -t 2 "$gw" >/dev/null 2>&1; then ok "brama (router) odpowiada"; else moze "brama nie odpowiada na ping (czesto blokowany)"; fi
  else
    zle "brak trasy domyslnej (nie polaczono z siecia)"
  fi
  if ping -c 2 -t 3 1.1.1.1 >/dev/null 2>&1 || ping -c 2 -t 3 8.8.8.8 >/dev/null 2>&1; then
    ok "ping do internetu (1.1.1.1 / 8.8.8.8)"
  else
    moze "brak odpowiedzi na ping z internetu"
  fi
  if dscacheutil -q host -a name "$HOST" 2>/dev/null | grep -q '^ip_address'; then ok "DNS ($HOST)"; else zle "DNS nie dziala"; wynik=1; fi
  tresc=$(curl -fsS -m 10 "$URL" 2>/dev/null)
  case "$tresc" in
    *Success*) ok "internet (HTTP)" ;;
    "") zle "internet (HTTP) nie dziala"; wynik=1 ;;
    *) zle "inna odpowiedz HTTP - siec moze wymagac logowania w przegladarce (hotel, lotnisko)"; wynik=1 ;;
  esac
  return "$wynik"
}

echo
echo "-> Test polaczenia"
dziala=1
test_sieci && dziala=0
dns=$(scutil --dns 2>/dev/null | awk '/nameserver\[/ { print $3 }' | sort -u | tr '\n' ' ')
[ -n "$dns" ] && echo "      DNS: $dns"
px=$(scutil --proxy 2>/dev/null | awk '/(HTTP|HTTPS)Enable : 1/ { print "tak" }' | head -1)
[ -n "$px" ] && echo "   INFO: wlaczone proxy - Ustawienia systemowe > Siec > (polaczenie) > Szczegoly > Proxy"
hosty=$(grep -cvE '^[[:space:]]*(#|$)|localhost|broadcasthost' /etc/hosts 2>/dev/null)
[ "${hosty:-0}" -gt 0 ] && echo "   INFO: /etc/hosts zawiera dodatkowe wpisy: $hosty"

lekki=1
if [ "$dziala" -eq 0 ]; then
  echo
  echo "Siec dziala."
  pytaj "Mimo to wykonac lekki reset (cache DNS, DHCP, Wi-Fi - na chwile rozlaczy)?" || lekki=0
fi

# ------------------------------------------------ LEKKI RESET ---
if [ "$lekki" -eq 1 ]; then
  echo
  echo "Haslo: wpisz haslo swojego konta (administratora)"
  sudo -v || { echo "BLAD: bez sudo reset nie jest mozliwy"; exit 1; }

  echo
  echo "-> Czyszczenie cache DNS"
  sudo dscacheutil -flushcache && sudo killall -HUP mDNSResponder && echo "   wyczyszczony" || { echo "BLAD: cache DNS"; bledy=$((bledy+1)); }

  echo
  echo "-> Odnowienie adresow DHCP"
  for i in $(ifconfig -l); do
    case "$i" in en*) ;; *) continue ;; esac
    ifconfig "$i" 2>/dev/null | grep -q 'status: active' || continue
    if ipconfig getpacket "$i" >/dev/null 2>&1; then
      sudo ipconfig set "$i" DHCP && echo "   $i: odnowiono"
    fi
  done

  if [ -n "$wifi" ]; then
    echo
    echo "-> Wi-Fi ($wifi): wylaczenie i wlaczenie"
    stan=$(networksetup -getairportpower "$wifi" 2>/dev/null | awk '{ print $NF }')
    [ "$stan" = Off ] && echo "   Wi-Fi bylo wylaczone - wlaczam"
    networksetup -setairportpower "$wifi" off; sleep 3
    networksetup -setairportpower "$wifi" on
    echo "   czekam na polaczenie (do 30 s)..."
    n=0
    while [ "$n" -lt 15 ] && ! route -n get default >/dev/null 2>&1; do sleep 2; n=$((n+1)); done
    sleep 3
  fi

  echo
  echo "-> Test po lekkim resecie"
  dziala=1
  test_sieci && dziala=0
fi

# ------------------------------------------------ PELNY RESET ---
restart=0
if [ "$dziala" -ne 0 ]; then
  echo
  echo "Pelny reset: usuniecie konfiguracji sieci ($SC) - macOS utworzy ja od nowa po restarcie."
  echo "  - kasuje lokalizacje sieci, recznie ustawione adresy IP i DNS, profile VPN dodane recznie"
  echo "  - do sieci Wi-Fi trzeba sie bedzie polaczyc ponownie (hasla zostaja w peku kluczy)"
  echo "  - kopia plikow trafi na pulpit"
  if pytaj "Wykonac pelny reset (potem restart)?"; then
    kopia="$HOME/Desktop/siec-przed-resetem-$(date +%Y%m%d-%H%M)"
    mkdir -p "$kopia"
    for f in NetworkInterfaces.plist preferences.plist com.apple.network.identification.plist \
             com.apple.airport.preferences.plist com.apple.wifi.message-tracer.plist; do
      [ -f "$SC/$f" ] || continue
      sudo cp -p "$SC/$f" "$kopia/" && sudo rm -f "$SC/$f" && echo "   usunieto $f (kopia na pulpicie)"
    done
    sudo chown -R "$(id -u)" "$kopia" 2>/dev/null
    restart=1
  fi
fi

echo
if [ "$dziala" -eq 0 ]; then echo "== Gotowe: siec dziala =="
elif [ "$restart" -eq 1 ]; then echo "== Konfiguracja sieci usunieta - po restarcie polacz sie z siecia ponownie =="
else
  echo "== Siec nadal nie dziala =="
  echo "Sprawdz kabel / router (wylacz na 30 s), haslo Wi-Fi. Diagnostyka Wi-Fi: przytrzymaj Option i kliknij"
  echo "ikone Wi-Fi na pasku menu > Otworz Diagnostyke sieci bezprzewodowej."
fi
[ "$bledy" -gt 0 ] && echo "Bledy: $bledy"
if [ "$restart" -eq 1 ] && pytaj "Uruchomic ponownie teraz?"; then sudo shutdown -r now; fi
exit 0
