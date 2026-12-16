#!/bin/bash
# Test pamieci RAM macOS:
#   pamiec, obciazenie i swap, raporty awarii jadra (panic) wskazujace na
#   pamiec, test w dzialajacym systemie (memtester z Homebrew - instalacja
#   po potwierdzeniu) i instrukcja Diagnostyki Apple (pelny test sprzetu).
# Dziala z /bin/bash 3.2 z macOS. Haslo sudo do testu memtester.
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
echo "== Test pamieci RAM: macOS $(sw_vers -productVersion) ($(uname -m)) =="

echo
echo "-> Pamiec"
system_profiler SPMemoryDataType 2>/dev/null | grep -E 'Memory:|Type:|Size:|Speed:|Manufacturer:|Status:' | sed 's/^ */   /'
echo "   swap: $(sysctl -n vm.swapusage 2>/dev/null)"
memory_pressure -Q 2>/dev/null | sed 's/^/   /'

echo
echo "-> Raporty awarii jadra (panic) z 90 dni"
p=$(find /Library/Logs/DiagnosticReports "$HOME/Library/Logs/DiagnosticReports" -maxdepth 2 \( -name '*.panic' -o -name 'panic-full*' -o -name 'Kernel*' \) -mtime -90 2>/dev/null)
if [ -z "$p" ]; then
  echo "   brak"
else
  echo "   liczba: $(printf '%s\n' "$p" | wc -l | tr -d ' ')"
  m=$(printf '%s\n' "$p" | while IFS= read -r f; do grep -liE 'memory|ECC|DRAM|page fault|zone_require|kalloc' "$f" 2>/dev/null; done)
  if [ -n "$m" ]; then echo "   z nich wskazuja na pamiec: $(printf '%s\n' "$m" | wc -l | tr -d ' ') - warto zrobic test"
  else echo "   zadna nie wskazuje wprost na pamiec"; fi
fi

echo
echo "Rodzaj testu:"
echo "  1 - w dzialajacym systemie (memtester): sprawdza czesc wolnej pamieci, 5-20 minut"
echo "  2 - Diagnostyka Apple: pelny test sprzetu przy starcie (instrukcja)"
echo "  0 - bez testu"
printf 'Wybierz [1]: '
read -r wyb || wyb=0
wyb=${wyb:-1}

case "$wyb" in
1)
  if wymagaj memtester memtester "test pamieci w dzialajacym systemie"; then
    wolna=$(vm_stat | awk -v ps="$(pagesize)" '/Pages free|Pages inactive|Pages speculative/ { gsub(/\./, "", $NF); s += $NF } END { print int(s * ps / 1048576) }')
    mb=$(( wolna * 6 / 10 )); [ "$mb" -gt 4096 ] && mb=4096; [ "$mb" -lt 256 ] && mb=256
    printf 'Ile MB sprawdzic (wolne okolo: %s MB) [%s]: ' "$wolna" "$mb"
    read -r ile || ile=""
    case "$ile" in ''|*[!0-9]*) ile=$mb ;; esac
    echo
    echo "-> memtester ${ile}M, 1 przebieg (zamknij inne programy; Ctrl+C przerywa)"
    echo "Haslo: wpisz haslo swojego konta (administratora) - test blokuje pamiec w RAM"
    if sudo "$(command -v memtester)" "${ile}M" 1; then
      echo; echo "== Wynik: brak bledow w sprawdzonych ${ile} MB =="
      echo "Test nie obejmuje calej pamieci - przy dalszych problemach uzyj Diagnostyki Apple (2)."
    else
      echo; echo "== Wynik: WYKRYTO BLEDY PAMIECI albo test przerwano - przy bledach skontaktuj sie z serwisem Apple =="
    fi
  fi ;;
2)
  echo
  if [ "$(uname -m)" = arm64 ]; then
    echo "Apple Silicon: wylacz Maca, przytrzymaj przycisk zasilania do 'Wczytywanie opcji',"
    echo "potem nacisnij i przytrzymaj Cmd+D."
  else
    echo "Intel: uruchom ponownie i od razu przytrzymaj klawisz D, az pojawi sie ekran wyboru jezyka."
  fi
  echo "Test trwa 2-5 minut. Kody bledow pamieci zaczynaja sie od PPM (np. PPM001) - zapisz je dla serwisu."
  echo "Kody: support.apple.com/HT203747"
  pytaj "Wylaczyc Maca teraz?" && sudo shutdown -h now ;;
*) echo "Bez testu." ;;
esac
