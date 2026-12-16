#!/bin/bash
# Migawka macOS przed zmianami (odpowiednik punktu przywracania):
#   lokalna migawka APFS (tmutil localsnapshot) - natychmiastowa, na tym samym
#   dysku, macOS usuwa ja sam po ok. 24 h albo gdy brakuje miejsca;
#   stan Time Machine i - po potwierdzeniu - pelna kopia zapasowa teraz.
#   Sprawdza, ze migawka powstala, i pokazuje ostatnie migawki.
# Dziala z /bin/bash 3.2 z macOS. Prosi o haslo sudo.
set -u
echo "== Migawka systemu: macOS $(sw_vers -productVersion) =="

pytaj() {
  printf '%s [t/N]: ' "$1"
  read -r odp || return 1
  case "$odp" in [tTyY]*) return 0 ;; esac
  return 1
}
migawki() { tmutil listlocalsnapshots / 2>/dev/null | grep -E 'com\.apple\.TimeMachine\.' ; }

fs=$(diskutil info / 2>/dev/null | awk -F': *' '/Type \(Bundle\)/ { print $2 }')
if [ "$fs" != apfs ]; then
  echo "BLAD: dysk systemowy nie jest APFS ($fs) - lokalne migawki niedostepne. Uzyj Time Machine."
  exit 1
fi
wolne=$(df -Pk / | awk 'NR == 2 { print int($4 / 1024 / 1024) }')
echo "Wolne miejsce: ${wolne} GB"
[ "${wolne:-0}" -lt 5 ] && echo "UWAGA: malo wolnego miejsca - macOS moze szybko usunac migawke"

echo
echo "Haslo: wpisz haslo swojego konta (administratora)"
sudo -v || { echo "BLAD: bez sudo nie da sie utworzyc migawki"; exit 1; }

# ------------------------------------------------ MIGAWKA APFS ---
przed=$(migawki | wc -l | tr -d ' ')
echo
echo "-> Tworzenie lokalnej migawki APFS"
wynik=$(sudo tmutil localsnapshot 2>&1)
printf '%s\n' "$wynik" | sed 's/^/   /'
sleep 2
po=$(migawki | wc -l | tr -d ' ')
ok=0
if [ "$po" -gt "$przed" ] || printf '%s' "$wynik" | grep -q 'Created local snapshot'; then
  ok=1
  echo "   migawka utworzona"
else
  echo "   BLAD: migawka nie powstala"
  echo "   Na niektorych wersjach macOS lokalne migawki dzialaja tylko z wlaczonym Time Machine"
  echo "   (Ustawienia systemowe > Ogolne > Time Machine > dodaj dysk kopii zapasowej)."
fi
echo
echo "Lokalne migawki (najnowsze na koncu):"
migawki | tail -n 5 | sed 's/^/   /'
[ "$po" -eq 0 ] && echo "   brak"

# ------------------------------------------------ TIME MACHINE ---
echo
echo "-> Time Machine"
cel=$(tmutil destinationinfo 2>/dev/null | awk -F': *' '/^Name/ { print $2 }' | head -1)
if [ -z "$cel" ]; then
  echo "   nie skonfigurowany - lokalna migawka to jedyne zabezpieczenie, i to tylko na ok. 24 h."
  echo "   Pelna kopia zapasowa: podlacz dysk zewnetrzny > Ustawienia systemowe > Ogolne > Time Machine."
else
  echo "   dysk kopii: $cel"
  ost=$(tmutil latestbackup 2>/dev/null)
  if [ -n "$ost" ]; then echo "   ostatnia kopia: $(basename "$ost")"
  else echo "   ostatnia kopia: nieznana (Terminal potrzebuje 'Pelnego dostepu do dysku', zeby ja odczytac)"; fi
  if pytaj "   Zrobic pelna kopie Time Machine teraz (dysk kopii musi byc podlaczony; moze potrwac dlugo)?"; then
    echo "   kopia w toku - mozesz pracowac; postep: ikona Time Machine na pasku menu"
    if sudo tmutil startbackup --auto --block; then echo "   kopia zakonczona"
    else echo "   BLAD: kopia nie powiodla sie (dysk kopii podlaczony?)"; fi
  fi
fi

echo
echo "Jak przywrocic z migawki: uruchom tryb odzyskiwania (Apple Silicon: przytrzymaj przycisk zasilania;"
echo "Intel: Cmd+R przy starcie) > Odtworz z Time Machine > wybierz dysk systemowy i migawke."
echo "Pojedyncze pliki: Finder > folder > Time Machine na pasku menu > Przegladaj kopie Time Machine."
echo
if [ "$ok" -eq 1 ]; then echo "== Gotowe: migawka utworzona =="; else echo "== Nie udalo sie utworzyc migawki =="; fi
exit 0
