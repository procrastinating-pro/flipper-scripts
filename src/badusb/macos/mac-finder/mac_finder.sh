#!/bin/bash
# Restart Findera i Docka macOS (odpowiednik restartu Eksploratora Windows):
#   restart Findera, Docka, paska menu, Centrum sterowania i powiadomien,
#   reset podgladu Quick Look; odbudowa cache ikon (haslo) i reset ukladu
#   Launchpada tylko po potwierdzeniu. Okna programow zostaja otwarte.
# Dziala z /bin/bash 3.2 z macOS.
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
echo "== Restart Findera i Docka: macOS $(sw_vers -productVersion) =="
restart_ikon=0

echo
if pytaj "Odbudowac cache ikon (zle lub puste ikony; wymaga hasla administratora)?"; then
  echo "Haslo: wpisz haslo swojego konta (administratora)"
  if sudo -v; then
    sudo rm -rf /Library/Caches/com.apple.iconservices.store 2>/dev/null
    sudo find /private/var/folders/ \( -name com.apple.dock.iconcache -o -name com.apple.iconservices \) -maxdepth 4 -exec rm -rf {} + 2>/dev/null
    echo "   cache ikon usuniety (pelna odbudowa po restarcie Maca)"
    restart_ikon=1
  fi
fi
if pytaj "Przywrocic domyslny uklad Launchpada (aplikacje wroca do kolejnosci alfabetycznej)?"; then
  defaults write com.apple.dock ResetLaunchPad -bool true && echo "   uklad Launchpada zostanie zresetowany"
fi

echo
echo "-> Podglad Quick Look"
qlmanage -r >/dev/null 2>&1 && qlmanage -r cache >/dev/null 2>&1 && echo "   zresetowany"

echo
echo "-> Restart Findera, Docka i paska menu"
for p in Finder Dock SystemUIServer ControlCenter NotificationCenter; do
  killall "$p" 2>/dev/null && echo "   $p"
done
echo "   (uruchomia sie same za chwile)"
sleep 3
pgrep -x Finder >/dev/null || open -a Finder

echo
echo "== Gotowe: Finder i Dock zrestartowane =="
[ "$restart_ikon" -eq 1 ] && echo "Uruchom Maca ponownie, zeby ikony odbudowaly sie w pelni."
echo "Finder dalej sie zawiesza: sprawdz, czy nie wisi na odlaczonym dysku sieciowym lub zewnetrznym."
