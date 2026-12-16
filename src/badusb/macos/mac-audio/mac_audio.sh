#!/bin/bash
# Reset dzwieku macOS:
#   urzadzenia audio, domyslne wyjscie, glosnosc i wyciszenie (wlaczenie po
#   potwierdzeniu), restart Core Audio; usuniecie zapamietanych ustawien
#   audio i dzwiek testowy tylko po potwierdzeniu.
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
echo "== Reset dzwieku: macOS $(sw_vers -productVersion) =="

stan() {
  echo "   urzadzenia:"
  system_profiler SPAudioDataType 2>/dev/null | awk '
    /^        [^ ].*:$/ { n = $0; sub(/^ +/, "", n); sub(/:$/, "", n) }
    /Default Output Device: Yes/ { print "     * " n " (domyslne wyjscie)" }
    /Default Input Device: Yes/ { print "       " n " (domyslne wejscie)" }'
  vol=$(osascript -e 'output volume of (get volume settings)' 2>/dev/null)
  mute=$(osascript -e 'output muted of (get volume settings)' 2>/dev/null)
  echo "   glosnosc: ${vol:-?}%, wyciszone: ${mute:-?}"
}

echo
echo "-> Stan dzwieku"
stan
mute=$(osascript -e 'output muted of (get volume settings)' 2>/dev/null)
vol=$(osascript -e 'output volume of (get volume settings)' 2>/dev/null)
if [ "$mute" = true ]; then
  pytaj "   Dzwiek jest WYCISZONY. Wlaczyc?" && osascript -e 'set volume without output muted' && echo "   wlaczony"
fi
case "$vol" in ''|*[!0-9]*) ;; *) [ "$vol" -lt 10 ] && pytaj "   Glosnosc jest bardzo niska ($vol%). Ustawic 50%?" && osascript -e 'set volume output volume 50' && echo "   ustawiono 50%" ;; esac

echo
echo "Haslo: wpisz haslo swojego konta (administratora)"
sudo -v || { echo "BLAD: bez sudo restart Core Audio nie jest mozliwy"; exit 1; }
echo
echo "-> Restart Core Audio (dzwiek zniknie na 1-2 sekundy)"
if sudo launchctl kickstart -k system/com.apple.audio.coreaudiod 2>/dev/null || sudo killall coreaudiod 2>/dev/null; then
  echo "   zrestartowany"
else
  echo "   BLAD: nie udalo sie zrestartowac coreaudiod"
fi
sleep 2
echo
echo "-> Stan po restarcie"
stan

echo
echo "Gdy dzwiek dalej nie dziala, mozna usunac zapamietane ustawienia audio (format, glosnosci"
echo "urzadzen, konfiguracje z Ustawien Audio MIDI) - macOS utworzy je od nowa."
if pytaj "Usunac zapamietane ustawienia audio?"; then
  sudo rm -f /Library/Preferences/Audio/com.apple.audio.DeviceSettings.plist \
             /Library/Preferences/Audio/com.apple.audio.SystemSettings.plist 2>/dev/null
  rm -f "$HOME/Library/Preferences/com.apple.audio.AudioMIDISetup.plist" 2>/dev/null
  sudo launchctl kickstart -k system/com.apple.audio.coreaudiod 2>/dev/null || sudo killall coreaudiod 2>/dev/null
  sleep 2
  echo "   usuniete"; stan
fi

echo
if pytaj "Odtworzyc dzwiek testowy?"; then afplay /System/Library/Sounds/Glass.aiff; fi

echo
echo "== Gotowe =="
echo "Wybor wyjscia: Ustawienia systemowe > Dzwiek. Sluchawki Bluetooth: reset-bluetooth-mac.txt."
