#!/bin/bash
# Naprawa macOS:
#   1. sprawdzenie dysku na zywo (diskutil verifyVolume / verifyDisk) i SMART
#   2. stan zabezpieczen systemu (SIP, Gatekeeper, podpisany wolumin systemowy)
#   3. po potwierdzeniu: naprawa uprawnien w katalogu domowym, odbudowa bazy
#      "Otworz za pomoca" (Launch Services), ponowne indeksowanie Spotlight,
#      zadania konserwacyjne (periodic), czyszczenie cache czcionek i DNS
# Dziala z /bin/bash 3.2 z macOS. Prosi o haslo sudo.
set -u
echo "== Naprawa: macOS $(sw_vers -productVersion) ($(uname -m)) =="
bledy=0
uwagi=0
restart=0

pytaj() {
  printf '%s [t/N]: ' "$1"
  read -r odp || return 1
  case "$odp" in [tTyY]*) return 0 ;; esac
  return 1
}
krok() { echo; echo "-> $*"; }
uwaga() { echo "UWAGA: $*"; uwagi=$((uwagi+1)); }

echo "Haslo: wpisz haslo swojego konta (administratora)"
sudo -v || { echo "BLAD: bez sudo naprawa nie jest mozliwa"; exit 1; }

# Wolumin danych (APFS: /System/Volumes/Data) i dysk fizyczny z systemem
dane=/System/Volumes/Data
[ -d "$dane" ] || dane=/
fizyczny=$(diskutil info / 2>/dev/null | awk -F': *' '/APFS Physical Store/ { print $2 }' | sed 's/s[0-9]*$//')
[ -n "$fizyczny" ] || fizyczny=$(diskutil info / 2>/dev/null | awk -F': *' '/Part of Whole/ { print $2 }')

# ------------------------------------------------ 1. DYSK ---
krok "Wolumin systemowy (diskutil verifyVolume /, kilka minut)"
napraw_dysk=0
tmp=$(mktemp /tmp/mac_repair.XXXXXX)
if sudo diskutil verifyVolume / >"$tmp" 2>&1; then
  tail -n 2 "$tmp" | sed 's/^/   /'
else
  tail -n 6 "$tmp" | sed 's/^/   /'
  uwaga "wolumin systemowy wymaga naprawy - patrz instrukcja na koncu"
  napraw_dysk=1
fi

if [ "$dane" != / ]; then
  krok "Wolumin danych ($dane)"
  if sudo diskutil verifyVolume "$dane" >"$tmp" 2>&1; then
    tail -n 2 "$tmp" | sed 's/^/   /'
  else
    tail -n 6 "$tmp" | sed 's/^/   /'
    uwaga "wolumin danych wymaga naprawy - patrz instrukcja na koncu"
    napraw_dysk=1
  fi
fi
rm -f "$tmp"

if [ -n "$fizyczny" ]; then
  krok "Dysk fizyczny ($fizyczny): mapa partycji i SMART"
  if sudo diskutil verifyDisk "$fizyczny" >/dev/null 2>&1; then echo "   mapa partycji OK"
  else uwaga "mapa partycji dysku $fizyczny zglasza problem"; napraw_dysk=1; fi
  smart=$(diskutil info "$fizyczny" 2>/dev/null | awk -F': *' '/SMART Status/ { print $2 }')
  echo "   SMART: ${smart:-brak danych}"
  case "$smart" in Failing*) uwaga "SMART: dysk sie psuje - NATYCHMIAST zrob kopie zapasowa" ;; esac
fi

# ------------------------------------------------ 2. ZABEZPIECZENIA ---
krok "Zabezpieczenia systemu"
sip=$(csrutil status 2>/dev/null)
echo "   SIP: ${sip#System Integrity Protection status: }"
printf '%s' "$sip" | grep -q 'enabled' || uwaga "Ochrona integralnosci systemu (SIP) wylaczona - wlaczysz ja w trybie odzyskiwania: csrutil enable"
gk=$(spctl --status 2>/dev/null)
echo "   Gatekeeper: $gk"
case "$gk" in *disabled*) uwaga "Gatekeeper wylaczony - wlacz: sudo spctl --master-enable" ;; esac
ssv=$(diskutil apfs list 2>/dev/null | awk '/Snapshot Sealed/ { print $NF; exit }')
[ -n "$ssv" ] && echo "   podpisany wolumin systemowy (sealed): $ssv"

# ------------------------------------------------ 3. NAPRAWY ---
echo
echo "Naprawy opcjonalne (kazda po potwierdzeniu):"

echo
if pytaj "1/5 Naprawic uprawnienia w katalogu domowym (diskutil resetUserPermissions, kilka minut)?"; then
  if sudo diskutil resetUserPermissions / "$(id -u)"; then
    echo "   uprawnienia naprawione"
    restart=1
  else
    echo "   nie udalo sie - nadaj Terminalowi 'Pelny dostep do dysku' (Ustawienia > Prywatnosc i ochrona) albo"
    echo "   wykonaj to w trybie odzyskiwania: Terminal > diskutil resetUserPermissions / $(id -u)"
    bledy=$((bledy+1))
  fi
fi

if pytaj "2/5 Odbudowac baze 'Otworz za pomoca' (duplikaty i zle ikony aplikacji)?"; then
  lsr=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
  if [ -x "$lsr" ]; then
    "$lsr" -kill -r -domain local -domain system -domain user >/dev/null 2>&1
    echo "   baza odbudowana (Finder moze przez chwile wolniej pokazywac ikony)"
    killall Finder 2>/dev/null
  else
    echo "   brak lsregister - pomijam"
  fi
fi

if pytaj "3/5 Zindeksowac ponownie Spotlight (wyszukiwanie nie znajduje plikow; indeksowanie trwa do godziny)?"; then
  if sudo mdutil -E / >/dev/null 2>&1; then echo "   indeks usuniety - Spotlight buduje go od nowa w tle"
  else echo "   BLAD: mdutil -E /"; bledy=$((bledy+1)); fi
fi

if pytaj "4/5 Wyczyscic cache czcionek i DNS (zle wyswietlane czcionki, strony sie nie laduja)?"; then
  sudo atsutil databases -remove >/dev/null 2>&1 && echo "   cache czcionek usuniety (odbuduje sie po restarcie)" && restart=1
  sudo dscacheutil -flushcache && sudo killall -HUP mDNSResponder && echo "   cache DNS wyczyszczony"
fi

if pytaj "5/5 Uruchomic zadania konserwacyjne macOS (periodic daily weekly monthly, 1-2 minuty)?"; then
  if [ -x /usr/sbin/periodic ]; then
    sudo periodic daily weekly monthly && echo "   wykonane" || { echo "   BLAD: periodic"; bledy=$((bledy+1)); }
  else
    echo "   brak periodic w tej wersji macOS - pomijam"
  fi
fi

# ------------------------------------------------ PODSUMOWANIE ---
echo
if [ "$napraw_dysk" -eq 1 ]; then
  echo "NAPRAWA DYSKU: dysku z dzialajacym systemem nie da sie naprawic. Uruchom tryb odzyskiwania:"
  if [ "$(uname -m)" = arm64 ]; then
    echo "  wylacz Maca, przytrzymaj przycisk zasilania do 'Wczytywanie opcji', wybierz Opcje > Dalej,"
  else
    echo "  uruchom ponownie i przytrzymaj Cmd+R do pojawienia sie logo,"
  fi
  echo "  potem Narzedzie dyskowe > Widok > Pokaz wszystkie urzadzenia > Pierwsza pomoc: najpierw"
  echo "  woluminy, potem kontener, na koncu dysk. Przedtem zrob kopie zapasowa (Time Machine)."
fi
if [ "$bledy" -eq 0 ] && [ "$uwagi" -eq 0 ]; then echo "== Gotowe: nie znaleziono problemow =="
elif [ "$bledy" -eq 0 ]; then echo "== Gotowe, uwagi: $uwagi (patrz wyzej) =="
else echo "== Zakonczono: bledy $bledy, uwagi $uwagi =="
fi
if [ "$restart" -eq 1 ]; then
  echo "Zalecany restart, zeby zmiany zadzialaly."
  if pytaj "Uruchomic ponownie teraz?"; then sudo shutdown -r now; fi
fi
