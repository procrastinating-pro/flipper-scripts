#!/bin/bash
# Reset kolejki drukarki macOS (CUPS):
#   drukarki i zadania, usuniecie zawieszonych zadan, restart CUPS, wznowienie
#   wstrzymanych drukarek; strona testowa i pelny reset systemu drukowania
#   (usuwa wszystkie drukarki) tylko po potwierdzeniu.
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
echo "== Reset kolejki drukarki: macOS $(sw_vers -productVersion) =="
bledy=0

echo "Haslo: wpisz haslo swojego konta (administratora)"
sudo -v || { echo "BLAD: bez sudo reset nie jest mozliwy"; exit 1; }

drukarki() {
  local d st z dom
  dom=$(LC_ALL=C lpstat -d 2>/dev/null | awk -F': ' '{ print $2 }')
  LC_ALL=C lpstat -p 2>/dev/null | awk '/^printer / { print $2 }' | while read -r d; do
    st=$(LC_ALL=C lpstat -p "$d" 2>/dev/null | head -1 | sed -E 's/^printer [^ ]+ //')
    z=$(lpstat -o "$d" 2>/dev/null | wc -l | tr -d ' ')
    printf '   %s%s - %s, zadan w kolejce: %s\n' "$d" "$([ "$d" = "$dom" ] && echo ' (domyslna)')" "$st" "$z"
  done
  LC_ALL=C lpstat -p 2>/dev/null | grep -q '^printer' || echo "   brak drukarek - dodaj ja w Ustawieniach systemowych > Drukarki i skanery"
}

echo
echo "-> Drukarki przed resetem"
drukarki

echo
echo "-> Usuwanie zadan z kolejki"
n=$(lpstat -o 2>/dev/null | wc -l | tr -d ' ')
sudo cancel -a - 2>/dev/null
sudo launchctl stop org.cups.cupsd 2>/dev/null
pliki=$(sudo find /private/var/spool/cups -maxdepth 1 -type f -name '[cd][0-9]*' 2>/dev/null | wc -l | tr -d ' ')
sudo find /private/var/spool/cups -maxdepth 1 -type f -name '[cd][0-9]*' -delete 2>/dev/null
echo "   anulowano zadan: $n, usunieto plikow z kolejki: $pliki"

echo
echo "-> Restart CUPS"
if sudo launchctl kickstart -k system/org.cups.cupsd 2>/dev/null; then echo "   dziala"
else echo "BLAD: restart CUPS"; bledy=$((bledy+1)); fi
sleep 2

echo
echo "-> Wznawianie wstrzymanych drukarek"
w=0
for d in $(LC_ALL=C lpstat -p 2>/dev/null | awk '/^printer / && / disabled/ { print $2 }'); do
  sudo cupsenable "$d" && echo "   $d: wznowiona"; w=$((w+1))
done
for d in $(LC_ALL=C lpstat -a 2>/dev/null | awk '/not accepting/ { print $1 }'); do
  sudo cupsaccept "$d" && echo "   $d: przyjmuje zadania"; w=$((w+1))
done
[ "$w" -eq 0 ] && echo "   wszystkie drukarki byly aktywne"

echo
echo "-> Drukarki po resecie"
drukarki

dom=$(LC_ALL=C lpstat -d 2>/dev/null | awk -F': ' '/destination/ { print $2 }')
if [ -n "$dom" ]; then
  echo
  pytaj "Wydrukowac strone testowa na drukarce domyslnej ($dom)?" &&
    printf 'Strona testowa\n%s\n%s\n' "$(date)" "$(scutil --get ComputerName 2>/dev/null)" | lp -d "$dom" >/dev/null && echo "   wyslana"
fi

echo
echo "Pelny reset systemu drukowania usuwa WSZYSTKIE drukarki (trzeba je potem dodac od nowa)."
echo "Pomaga, gdy drukarka nadal nie drukuje po zwyklym resecie."
if pytaj "Wykonac pelny reset systemu drukowania?"; then
  for d in $(LC_ALL=C lpstat -p 2>/dev/null | awk '/^printer / { print $2 }'); do
    sudo lpadmin -x "$d" && echo "   usunieto: $d"
  done
  echo "   Dodaj drukarke ponownie: Ustawienia systemowe > Drukarki i skanery > Dodaj drukarke."
fi

echo
if [ "$bledy" -eq 0 ]; then echo "== Gotowe: kolejka drukarki wyczyszczona =="; else echo "== Zakonczono z bledami: $bledy =="; fi
