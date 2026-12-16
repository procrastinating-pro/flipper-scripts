#!/bin/bash
# Reset dzwieku Linux:
#   karty dzwiekowe (ALSA), serwer dzwieku (PipeWire / PulseAudio), domyslne
#   wyjscie, wyciszenie i glosnosc; restart serwera dzwieku; usuniecie
#   zapamietanych ustawien i dzwiek testowy tylko po potwierdzeniu.
# Brakujace narzedzia (pactl, firmware SOF dla nowych laptopow) instaluje po
# potwierdzeniu. Haslo sudo tylko przy instalacji.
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
echo "== Reset dzwieku: ${PRETTY_NAME:-Linux} =="

echo
echo "-> Karty dzwiekowe (ALSA)"
karty=$(grep -c '^ *[0-9]' /proc/asound/cards 2>/dev/null)
if [ "${karty:-0}" -gt 0 ]; then
  sed -n 's/^ *\([0-9]\+\) \[\([^]]*\)\]: \(.*\)/   \1: \3/p' /proc/asound/cards
else
  echo "   BRAK kart dzwiekowych - system nie widzi sprzetu audio (sterownik lub firmware)."
  if journalctl -k -b --no-pager 2>/dev/null | grep -qiE 'sof.*(firmware|error)|snd_sof'; then
    echo "   W dzienniku sa bledy SOF - nowe laptopy (Intel) potrzebuja firmware Sound Open Firmware."
    pytaj "   Zainstalowac firmware SOF?" && case "$pm" in
      apt) zainstaluj firmware-sof-signed 2>/dev/null || zainstaluj linux-firmware ;;
      dnf) zainstaluj alsa-sof-firmware ;;
      pacman|zypper) zainstaluj sof-firmware ;;
      *) zainstaluj sof-firmware ;;
    esac && echo "   Zainstalowano - uruchom komputer ponownie."
  fi
fi

if ! command -v pactl >/dev/null; then
  wymagaj pactl "sprawdzanie i ustawianie dzwieku" apt=pulseaudio-utils dnf=pulseaudio-utils pacman=libpulse zypper=pulseaudio-utils apk=pulseaudio-utils
fi

serwer=""
if pactl info >/dev/null 2>&1; then
  serwer=$(LC_ALL=C pactl info 2>/dev/null | awk -F': ' '/^Server Name/ { print $2 }')
fi
case "$serwer" in
  *PipeWire*) typ=pipewire ;;
  "") if pgrep -x pipewire >/dev/null; then typ=pipewire; elif pgrep -x pulseaudio >/dev/null; then typ=pulseaudio; else typ=brak; fi ;;
  *) typ=pulseaudio ;;
esac
echo
echo "-> Serwer dzwieku: ${serwer:-$typ}"

stan() {
  command -v pactl >/dev/null && pactl info >/dev/null 2>&1 || { echo "   serwer dzwieku nie odpowiada"; return; }
  local def
  def=$(pactl get-default-sink 2>/dev/null)
  echo "   wyjscia:"
  LC_ALL=C pactl list short sinks 2>/dev/null | awk -v d="$def" '{ printf "     %s %s (%s)\n", ($2 == d ? "*" : " "), $2, $NF }'
  [ -n "$def" ] || { echo "   brak domyslnego wyjscia"; return; }
  mute=$(LC_ALL=C pactl get-sink-mute @DEFAULT_SINK@ 2>/dev/null | awk '{ print $2 }')
  vol=$(pactl get-sink-volume @DEFAULT_SINK@ 2>/dev/null | grep -oE '[0-9]+%' | head -1)
  echo "   domyslne wyjscie: $def, glosnosc ${vol:-?}, wyciszone: ${mute:-?}"
}
stan

if command -v pactl >/dev/null && [ "$(LC_ALL=C pactl get-sink-mute @DEFAULT_SINK@ 2>/dev/null | awk '{ print $2 }')" = yes ]; then
  pytaj "   Wyjscie jest WYCISZONE. Wlaczyc dzwiek?" && pactl set-sink-mute @DEFAULT_SINK@ 0 && echo "   dzwiek wlaczony"
fi
v=$(pactl get-sink-volume @DEFAULT_SINK@ 2>/dev/null | grep -oE '[0-9]+%' | head -1 | tr -d %)
if [ -n "$v" ] && [ "$v" -lt 10 ]; then
  pytaj "   Glosnosc jest bardzo niska ($v%). Ustawic 50%?" && pactl set-sink-volume @DEFAULT_SINK@ 50% && echo "   ustawiono 50%"
fi

echo
echo "-> Restart serwera dzwieku"
case "$typ" in
  pipewire)
    systemctl --user restart wireplumber pipewire pipewire-pulse 2>/dev/null ||
      systemctl --user restart pipewire pipewire-pulse pipewire-media-session 2>/dev/null
    echo "   PipeWire i WirePlumber zrestartowane" ;;
  pulseaudio)
    systemctl --user restart pulseaudio 2>/dev/null || { pulseaudio -k 2>/dev/null; sleep 1; pulseaudio --start 2>/dev/null; }
    echo "   PulseAudio zrestartowany" ;;
  *) echo "   nie dziala ani PipeWire, ani PulseAudio - pomijam" ;;
esac
sleep 2
echo
echo "-> Stan po restarcie"
stan

echo
echo "Gdy dzwiek dalej nie dziala, mozna usunac zapamietane ustawienia dzwieku (glosnosci, domyslne"
echo "urzadzenia, profile kart) - serwer zacznie z ustawieniami fabrycznymi."
if pytaj "Usunac zapamietane ustawienia dzwieku?"; then
  case "$typ" in
    pipewire) systemctl --user stop wireplumber 2>/dev/null; rm -rf "$HOME/.local/state/wireplumber"
              systemctl --user restart wireplumber pipewire pipewire-pulse 2>/dev/null ;;
    pulseaudio) rm -f "$HOME"/.config/pulse/*-default-* "$HOME"/.config/pulse/*.tdb 2>/dev/null
                systemctl --user restart pulseaudio 2>/dev/null || pulseaudio -k 2>/dev/null ;;
  esac
  sleep 2
  echo "   ustawienia usuniete"; stan
fi

echo
if pytaj "Odtworzyc dzwiek testowy?"; then
  f=""
  for c in /usr/share/sounds/freedesktop/stereo/front-center.wav /usr/share/sounds/alsa/Front_Center.wav /usr/share/sounds/freedesktop/stereo/bell.oga; do
    [ -f "$c" ] && { f=$c; break; }
  done
  if [ -n "$f" ] && command -v pw-play >/dev/null; then pw-play "$f"
  elif [ -n "$f" ] && command -v paplay >/dev/null; then paplay "$f"
  elif command -v speaker-test >/dev/null; then speaker-test -t wav -c 2 -l 1 >/dev/null 2>&1
  else echo "   brak pliku testowego i programu do odtwarzania"; fi
fi

echo
echo "== Gotowe =="
echo "Sluchawki/glosnik Bluetooth: uzyj reset-bluetooth-linux.txt. Wybor wyjscia: Ustawienia > Dzwiek."
