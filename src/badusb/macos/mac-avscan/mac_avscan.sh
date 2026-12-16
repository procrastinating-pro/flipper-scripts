#!/bin/bash
# Skan antywirusowy macOS:
#   stan wbudowanej ochrony (XProtect, Gatekeeper, SIP), elementy uruchamiane
#   automatycznie spoza Apple, skan ClamAV (szybki / katalog domowy / Aplikacje
#   - do wyboru), wykryte pliki do kwarantanny tylko po potwierdzeniu.
# Brakujacy ClamAV (i Homebrew, jesli go nie ma) instaluje po potwierdzeniu.
# Dziala z /bin/bash 3.2 z macOS.
set -u
echo "== Skan antywirusowy: macOS $(sw_vers -productVersion) ($(uname -m)) =="
bledy=0
log=$(mktemp /tmp/skan-av.XXXXXX)
trap 'rm -f "$log"' EXIT

pytaj() {
  printf '%s [t/N]: ' "$1"
  read -r odp || return 1
  case "$odp" in [tTyY]*) return 0 ;; esac
  return 1
}
brew=""
znajdz_brew() {
  brew=""
  for b in "$(command -v brew 2>/dev/null)" /opt/homebrew/bin/brew /usr/local/bin/brew; do
    if [ -n "$b" ] && [ -x "$b" ]; then brew=$b; PATH="$(dirname "$b"):$PATH"; return 0; fi
  done
  return 1
}
znajdz_brew

# ------------------------------------------------ OCHRONA WBUDOWANA ---
echo
echo "-> Wbudowana ochrona macOS"
xp=""
for p in /Library/Apple/System/Library/CoreServices/XProtect.bundle /System/Library/CoreServices/XProtect.bundle; do
  [ -d "$p" ] && { xp=$(defaults read "$p/Contents/Info" CFBundleShortVersionString 2>/dev/null); break; }
done
echo "   XProtect (wbudowany antywirus Apple): wersja ${xp:-nieznana}"
ost=$(system_profiler SPInstallHistoryDataType 2>/dev/null | grep -A4 -E '^ +XProtect' | awk -F': ' '/Install Date/ { print $2 }' | tail -1)
[ -n "$ost" ] && echo "   ostatnia aktualizacja XProtect: $ost"
gk=$(spctl --status 2>/dev/null)
echo "   Gatekeeper: $gk"
case "$gk" in *disabled*) echo "   UWAGA: Gatekeeper wylaczony - wlacz: sudo spctl --master-enable" ;; esac
csrutil status 2>/dev/null | grep -q enabled || echo "   UWAGA: Ochrona integralnosci systemu (SIP) wylaczona"
echo "   Automatyczne aktualizacje ochrony: Ustawienia > Ogolne > Uaktualnienia > (i) > 'Instaluj pliki odpowiedzi"
echo "   bezpieczenstwa i pliki systemowe' powinno byc wlaczone."

echo
echo "-> Elementy uruchamiane automatycznie spoza Apple (najczestsze miejsce zlosliwego oprogramowania)"
n=0
for k in "$HOME/Library/LaunchAgents" /Library/LaunchAgents /Library/LaunchDaemons; do
  [ -d "$k" ] || continue
  for f in "$k"/*.plist; do
    [ -e "$f" ] || continue
    case "$(basename "$f")" in com.apple.*) continue ;; esac
    prog=$(/usr/libexec/PlistBuddy -c 'Print :Program' "$f" 2>/dev/null || /usr/libexec/PlistBuddy -c 'Print :ProgramArguments:0' "$f" 2>/dev/null)
    podpis=""
    if [ -n "$prog" ] && [ -e "$prog" ]; then
      podpis=$(codesign -dv "$prog" 2>&1 | awk -F= '/^TeamIdentifier/ { print $2 }')
      [ "$podpis" = "not set" ] && podpis="BRAK PODPISU"
    fi
    echo "   $f"
    echo "      -> ${prog:-?}  ${podpis:+(podpis: $podpis)}"
    n=$((n+1))
  done
done
[ "$n" -eq 0 ] && echo "   brak"
[ "$n" -gt 0 ] && echo "   Nieznany wpis lub program BEZ PODPISU w dziwnym miejscu (np. /tmp, ukryty folder) - sprawdz go."

# ------------------------------------------------ CLAMAV ---
if ! command -v clamscan >/dev/null; then
  echo
  echo "Do skanu plikow potrzebny jest ClamAV (darmowy antywirus, clamav.net), instalowany przez Homebrew."
  if [ -z "$brew" ]; then
    echo "Brak Homebrew (menedzer programow, brew.sh)."
    if pytaj "Zainstalowac Homebrew (oficjalny instalator, zapyta o haslo; kilka minut)?"; then
      /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)" || echo "BLAD: instalacja Homebrew"
      znajdz_brew
    fi
  fi
  if [ -n "$brew" ] && pytaj "Zainstalowac ClamAV (brew install clamav)?"; then
    "$brew" install clamav || echo "BLAD: brew install clamav"
  fi
fi

if command -v clamscan >/dev/null; then
  pref=$([ -n "$brew" ] && "$brew" --prefix 2>/dev/null)
  conf="$pref/etc/clamav/freshclam.conf"
  # Homebrew instaluje tylko plik przykladowy - utworz konfiguracje z niego
  if [ -n "$pref" ] && [ ! -f "$conf" ] && [ -f "$conf.sample" ]; then
    sed 's/^Example/#Example/' "$conf.sample" > "$conf" && echo "   utworzono $conf"
  fi
  echo
  echo "-> Aktualizacja sygnatur (freshclam)"
  freshclam --stdout 2>&1 | grep -vE '^[[:space:]]*$' | tail -n 6 | sed 's/^/   /'
  baza=$(ls "$pref/var/lib/clamav/"main.c?d "$pref/share/clamav/"main.c?d 2>/dev/null | head -1)
  if [ -z "$baza" ]; then
    echo "BLAD: brak bazy sygnatur ClamAV - sprawdz internet i uruchom ponownie"
    bledy=$((bledy+1))
  else
    echo
    echo "Rodzaj skanu:"
    echo "  1 - szybki: Pobrane, Pulpit, Dokumenty, autostart, katalogi tymczasowe (kilka minut)"
    echo "  2 - katalog domowy: wszystkie Twoje pliki (od kilkunastu minut do ponad godziny)"
    echo "  3 - katalog domowy i Aplikacje (dluzej)"
    echo "  0 - bez skanu"
    printf 'Wybierz [1]: '
    read -r wyb || wyb=0
    wyb=${wyb:-1}
    cele=""
    case "$wyb" in
      1) cele="$HOME/Downloads|$HOME/Desktop|$HOME/Documents|$HOME/Library/LaunchAgents|/Library/LaunchAgents|/Library/LaunchDaemons|/tmp|/private/var/tmp|/Users/Shared" ;;
      2) cele="$HOME" ;;
      3) cele="$HOME|/Applications" ;;
    esac
    if [ -n "$cele" ]; then
      echo
      echo "-> Skanowanie (wypisywane sa tylko zainfekowane pliki; Ctrl+C przerywa)"
      echo "   macOS moze zapytac o dostep Terminala do folderow - zezwol, zeby je sprawdzic."
      s=$(date +%s)
      old_ifs=$IFS; IFS='|'
      # shellcheck disable=SC2086
      set -- $cele
      IFS=$old_ifs
      istniejace=""
      for c in "$@"; do [ -e "$c" ] && istniejace="$istniejace|$c"; done
      IFS='|'; set -- ${istniejace#|}; IFS=$old_ifs
      [ -n "$istniejace" ] && clamscan -r -i --no-summary --max-filesize=100M --max-scansize=400M \
        --exclude-dir='/Library/(Caches|Containers/com\.apple\.)' --exclude-dir='\.Trash' --log="$log" "$@"
      kod=$?
      echo "   czas: $(( ($(date +%s) - s) / 60 )) min"
      case "$kod" in
        0) echo "   Nie wykryto zagrozen" ;;
        1) ;;
        *) echo "   UWAGA: clamscan zakonczyl sie kodem $kod (czesc plikow nie dala sie sprawdzic - brak dostepu)" ;;
      esac
      znalezione=$(sed -n 's/: [^:]* FOUND$//p' "$log" | sort -u)
      if [ -n "$znalezione" ]; then
        echo
        echo "Wykryte zagrozenia: $(printf '%s\n' "$znalezione" | wc -l | tr -d ' ')"
        grep ' FOUND$' "$log" | sort -u | head -40 | sed 's/^/   /'
        kw="$HOME/Kwarantanna-$(date +%Y%m%d-%H%M)"
        if pytaj "Przeniesc te pliki do kwarantanny ($kw, bez prawa wykonywania)?"; then
          mkdir -p "$kw" && chmod 700 "$kw"
          printf '%s\n' "$znalezione" | while IFS= read -r f; do
            [ -e "$f" ] || continue
            cel="$kw/$(printf '%s' "$f" | tr '/' '_')"
            if mv -- "$f" "$cel" 2>/dev/null || sudo mv -- "$f" "$cel"; then
              chmod 400 "$cel" 2>/dev/null; echo "$f" >> "$kw/00-skad.txt"
            else
              echo "BLAD: nie udalo sie przeniesc $f"
            fi
          done
          echo "   przeniesiono do $kw (oryginalne sciezki: 00-skad.txt)"
          echo "   Falszywy alarm? Przenies plik z powrotem recznie. Pewne zagrozenie? Usun folder."
        fi
      fi
    fi
  fi
else
  echo
  echo "Bez ClamAV pominieto skan plikow - sprawdzono tylko wbudowana ochrone i autostart."
fi

echo
if [ "$bledy" -eq 0 ]; then echo "== Gotowe =="; else echo "== Zakonczono z bledami: $bledy =="; fi
exit 0
