#!/bin/bash
# Reset aktualizacji macOS (odpowiednik resetu Windows Update):
#   diagnoza (wolne miejsce, zegar, serwery Apple, katalog beta / wlasny,
#   zarzadzanie MDM), restart uslug aktualizacji, przywrocenie katalogu Apple
#   po potwierdzeniu, ponowne wyszukanie aktualizacji. Niczego nie instaluje.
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
echo "== Reset aktualizacji: macOS $(sw_vers -productVersion) ($(uname -m)) =="
bledy=0

echo "Haslo: wpisz haslo swojego konta (administratora)"
sudo -v || { echo "BLAD: bez sudo reset nie jest mozliwy"; exit 1; }

echo
echo "-> Diagnoza"
wolne=$(df -Pk / | awk 'NR == 2 { print int($4 / 1024 / 1024) }')
echo "   wolne miejsce: ${wolne} GB"
[ "${wolne:-0}" -lt 25 ] && echo "   UWAGA: aktualizacje macOS potrzebuja zwykle 15-30 GB wolnego miejsca - zwolnij je (sprzatanie-mac.txt)"
if off=$(sntp -t 5 time.apple.com 2>/dev/null | awk '/[+-][0-9]/ { print $1; exit }'); [ -n "$off" ]; then
  echo "   roznica zegara: $off s"
  awk -v o="$off" 'BEGIN { exit !(o > 300 || o < -300) }' && echo "   UWAGA: zly czas psuje pobieranie aktualizacji - Ustawienia > Ogolne > Data i czas: ustaw automatycznie"
fi
for h in swscan.apple.com swdist.apple.com mesu.apple.com updates.cdn-apple.com; do
  kod=$(curl -s -m 8 -o /dev/null -w '%{http_code}' "https://$h/" 2>/dev/null)
  if [ -n "$kod" ] && [ "$kod" != 000 ]; then
    echo "   $h: dostepny"
  else
    echo "   $h: NIEDOSTEPNY (siec, DNS, zapora albo filtr tresci)"; bledy=$((bledy+1))
  fi
done
kat=$(defaults read /Library/Preferences/com.apple.SoftwareUpdate CatalogURL 2>/dev/null)
seed=/System/Library/PrivateFrameworks/Seeding.framework/Resources/seedutil
beta=""
[ -x "$seed" ] && beta=$(sudo "$seed" current 2>/dev/null | awk -F': ' '/Currently enrolled in/ { print $2 }')
[ -n "$kat" ] && echo "   wlasny katalog aktualizacji: $kat"
[ -n "$beta" ] && [ "$beta" != "(null)" ] && echo "   program beta: $beta"
if profiles status -type enrollment 2>/dev/null | grep -qi 'MDM enrollment: Yes'; then
  echo "   INFO: Mac zarzadzany przez MDM (firma/szkola) - aktualizacje moga byc opoznione przez administratora"
fi

if [ -n "$kat" ]; then
  echo
  pytaj "Przywrocic oficjalny katalog aktualizacji Apple (softwareupdate --clear-catalog)?" &&
    sudo softwareupdate --clear-catalog && echo "   przywrocono"
fi

echo
echo "-> Restart uslug aktualizacji"
for s in com.apple.softwareupdated com.apple.mobileassetd; do
  sudo launchctl kickstart -k "system/$s" >/dev/null 2>&1 && echo "   $s: zrestartowana"
done
killall SoftwareUpdateNotificationManager 2>/dev/null
killall "System Settings" "System Preferences" 2>/dev/null
sleep 3

echo
echo "-> Wyszukiwanie aktualizacji (moze potrwac kilka minut)"
lista=$(softwareupdate -l 2>&1)
printf '%s\n' "$lista" | grep -vE '^[[:space:]]*$' | sed 's/^/   /'
if printf '%s' "$lista" | grep -qiE 'error|could not|cannot'; then
  bledy=$((bledy+1))
fi

echo
if [ "$bledy" -eq 0 ]; then
  echo "== Gotowe: aktualizacje dzialaja =="
  echo "Zainstaluj je skryptem aktualizacja-mac.txt albo w Ustawieniach > Ogolne > Uaktualnienia."
else
  echo "== Zakonczono z bledami: $bledy =="
  echo "Brak polaczenia z serwerami Apple: reset-sieci-mac.txt. Dalej nie dziala: uruchom Maca w trybie"
  echo "bezpiecznym (Apple Silicon: przytrzymaj przycisk zasilania > Shift + Kontynuuj) i sprawdz tam."
fi
