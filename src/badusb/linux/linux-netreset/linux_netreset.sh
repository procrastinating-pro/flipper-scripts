#!/bin/bash
# Reset sieci Linux:
#   test (brama, ping, DNS, internet) -> lekki reset (cache DNS i ARP,
#   odblokowanie Wi-Fi, restart NetworkManagera / systemd-networkd) -> test;
#   pelny reset (odlaczenie kart od sterownika i ponowne podlaczenie) tylko po
#   potwierdzeniu. Brakujace curl instaluje po potwierdzeniu.
# Niczego nie zmienia w zapisanej konfiguracji sieci. Prosi o haslo sudo.
set -u
export PATH="$PATH:/usr/local/sbin:/usr/sbin:/sbin"
[ -r /etc/os-release ] && . /etc/os-release
echo "== Reset sieci: ${PRETTY_NAME:-Linux} =="
bledy=0
URL=http://detectportal.firefox.com/success.txt
HOST=detectportal.firefox.com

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
    apt) sudo apt-get install -y "$@" ;;
    dnf) sudo dnf install -y "$@" ;;
    pacman) sudo pacman -S --needed --noconfirm "$@" ;;
    zypper) sudo zypper --non-interactive install "$@" ;;
    apk) sudo apk add "$@" ;;
    *) echo "   zainstaluj recznie: $*"; return 1 ;;
  esac
}
ok() { printf '   [OK] %s\n' "$*"; }
zle() { printf '   [--] %s\n' "$*"; }
moze() { printf '   [ ?] %s\n' "$*"; }

# Test lacznosci; zwraca 0, gdy dziala DNS i internet (HTTP)
test_sieci() {
  local gw dev ip wynik=0
  gw=$(ip -4 route show default 2>/dev/null | awk 'NR == 1 { print $3 }')
  dev=$(ip -4 route show default 2>/dev/null | awk 'NR == 1 { for (i = 1; i <= NF; i++) if ($i == "dev") print $(i+1) }')
  if [ -n "$gw" ]; then
    ip=$(ip -4 -o addr show dev "$dev" 2>/dev/null | awk 'NR == 1 { print $4 }')
    ok "polaczenie: $dev, adres ${ip:-brak}, brama $gw"
    if ping -c 2 -W 1 "$gw" >/dev/null 2>&1; then ok "brama (router) odpowiada"; else moze "brama nie odpowiada na ping (czesto blokowany)"; fi
  else
    zle "brak trasy domyslnej (nie polaczono z siecia)"
  fi
  if ping -c 2 -W 2 1.1.1.1 >/dev/null 2>&1 || ping -c 2 -W 2 8.8.8.8 >/dev/null 2>&1; then
    ok "ping do internetu (1.1.1.1 / 8.8.8.8)"
  else
    moze "brak odpowiedzi na ping z internetu"
  fi
  if getent ahostsv4 "$HOST" >/dev/null 2>&1; then ok "DNS ($HOST)"; else zle "DNS nie dziala"; wynik=1; fi
  local tresc=""
  if command -v curl >/dev/null; then tresc=$(curl -fsS -m 10 "$URL" 2>/dev/null)
  elif command -v wget >/dev/null; then tresc=$(wget -qO- -T 10 "$URL" 2>/dev/null)
  fi
  case "$tresc" in
    success*) ok "internet (HTTP)" ;;
    "") zle "internet (HTTP) nie dziala"; wynik=1 ;;
    *) zle "inna odpowiedz HTTP - siec moze wymagac logowania w przegladarce (hotel, lotnisko)"; wynik=1 ;;
  esac
  return "$wynik"
}

if ! command -v curl >/dev/null && ! command -v wget >/dev/null; then
  echo "Brak curl i wget (test polaczenia z internetem)."
  if pytaj "Zainstalowac curl?"; then zainstaluj curl; fi
fi

echo
echo "-> Test polaczenia"
dziala=1
test_sieci && dziala=0
[ -s /etc/resolv.conf ] && echo "      DNS: $(awk '/^nameserver/ { printf "%s ", $2 }' /etc/resolv.conf)"
env | grep -qiE '^(http|https|all)_proxy=' && echo "   INFO: ustawione proxy w zmiennych srodowiskowych: $(env | grep -iE '^(http|https|all)_proxy=' | tr '\n' ' ')"
hosty=$(grep -cvE '^[[:space:]]*(#|$)|^[[:space:]]*(127\.|::1|fe00|ff0)|localhost|ip6-' /etc/hosts 2>/dev/null)
[ "${hosty:-0}" -gt 0 ] && echo "   INFO: /etc/hosts zawiera dodatkowe wpisy: $hosty"

lekki=0
if [ "$dziala" -eq 0 ]; then
  echo
  echo "Siec dziala."
  pytaj "Mimo to wykonac lekki reset (cache DNS, restart obslugi sieci - na chwile rozlaczy)?" && lekki=1
else
  lekki=1
fi

# ------------------------------------------------ LEKKI RESET ---
if [ "$lekki" -eq 1 ]; then
  echo
  echo "Haslo: wpisz haslo swojego konta (sudo)"
  sudo -v || { echo "BLAD: bez sudo reset nie jest mozliwy"; exit 1; }

  if command -v rfkill >/dev/null && rfkill list 2>/dev/null | grep -qi 'soft blocked: yes'; then
    echo
    echo "-> Wi-Fi / Bluetooth wylaczone programowo (rfkill)"
    rfkill list | sed 's/^/   /'
    if pytaj "   Odblokowac?"; then sudo rfkill unblock all && echo "   odblokowane"; fi
  fi
  if command -v rfkill >/dev/null && rfkill list 2>/dev/null | grep -qi 'hard blocked: yes'; then
    echo "   UWAGA: karta wylaczona sprzetowo - przelacznik lub klawisz Fn z antena w laptopie"
  fi

  echo
  echo "-> Czyszczenie cache DNS i ARP"
  if command -v resolvectl >/dev/null && systemctl is-active -q systemd-resolved 2>/dev/null; then
    sudo resolvectl flush-caches && echo "   systemd-resolved: wyczyszczony"
  fi
  systemctl is-active -q nscd 2>/dev/null && sudo systemctl restart nscd && echo "   nscd: zrestartowany"
  systemctl is-active -q dnsmasq 2>/dev/null && sudo systemctl restart dnsmasq && echo "   dnsmasq: zrestartowany"
  sudo ip neigh flush all 2>/dev/null && echo "   ARP: wyczyszczony"

  echo
  echo "-> Restart obslugi sieci"
  if systemctl is-active -q NetworkManager 2>/dev/null; then
    sudo systemctl restart NetworkManager && echo "   NetworkManager: zrestartowany" || { echo "BLAD: restart NetworkManager"; bledy=$((bledy+1)); }
    echo "   czekam na polaczenie (do 40 s)..."
    if command -v nm-online >/dev/null; then nm-online -q -t 40; else sleep 10; fi
  elif systemctl is-active -q systemd-networkd 2>/dev/null; then
    sudo systemctl restart systemd-networkd && echo "   systemd-networkd: zrestartowany" || { echo "BLAD: restart systemd-networkd"; bledy=$((bledy+1)); }
    sleep 10
  elif systemctl is-active -q networking 2>/dev/null; then
    sudo systemctl restart networking && echo "   networking (ifupdown): zrestartowany" || { echo "BLAD: restart networking"; bledy=$((bledy+1)); }
    sleep 10
  else
    echo "   nie rozpoznano uslugi sieci (NetworkManager / systemd-networkd / networking) - pomijam"
  fi

  echo
  echo "-> Test po lekkim resecie"
  dziala=1
  test_sieci && dziala=0
fi

# ------------------------------------------------ PELNY RESET ---
if [ "$dziala" -ne 0 ]; then
  echo
  # Fizyczne karty sieciowe (wirtualne - lo, docker, veth, virbr - nie maja urzadzenia)
  karty=""
  for n in /sys/class/net/*; do
    [ -e "$n/device/driver" ] || continue
    karty="$karty $(basename "$n")"
    echo "   karta $(basename "$n"): sterownik $(basename "$(readlink -f "$n/device/driver")")"
  done
  if [ -z "$karty" ]; then
    echo "Nie znaleziono fizycznych kart sieciowych."
  else
    echo "Pelny reset: odlaczenie kart od sterownika i ponowne podlaczenie (jak wyjecie i wlozenie karty)."
    echo "Siec zniknie na kilka sekund."
    if pytaj "Wykonac pelny reset?"; then
      for k in $karty; do
        drv=$(readlink -f "/sys/class/net/$k/device/driver")
        urz=$(basename "$(readlink -f "/sys/class/net/$k/device")")
        if echo "$urz" | sudo tee "$drv/unbind" >/dev/null; then
          sleep 2
          if echo "$urz" | sudo tee "$drv/bind" >/dev/null; then echo "   $k: podlaczona ponownie"
          else echo "BLAD: $k - nie udalo sie podlaczyc ponownie (restart komputera przywroci karte)"; bledy=$((bledy+1)); fi
        else
          echo "   $k: nie da sie odlaczyc - pomijam"
        fi
      done
      if systemctl is-active -q NetworkManager 2>/dev/null && command -v nm-online >/dev/null; then nm-online -q -t 40; else sleep 10; fi
      echo
      echo "-> Test po pelnym resecie"
      dziala=1
      test_sieci && dziala=0
    fi
  fi
fi

echo
if [ "$dziala" -eq 0 ]; then
  echo "== Gotowe: siec dziala =="
else
  echo "== Siec nadal nie dziala =="
  echo "Sprawdz kabel / router (wylacz na 30 s), haslo Wi-Fi, a po aktualizacji jadra - restart komputera."
  echo "Sterownik i bledy karty: sudo dmesg | grep -iE 'wlan|wifi|eth|firmware'"
fi
[ "$bledy" -gt 0 ] && echo "Bledy: $bledy"
exit 0
