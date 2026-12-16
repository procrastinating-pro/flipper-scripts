#!/bin/bash
# Skan antywirusowy Linux (ClamAV) i test rootkitow (rkhunter):
#   brakujace ClamAV / rkhunter instaluje po potwierdzeniu, aktualizuje
#   sygnatury, skanuje (szybki / katalog domowy / caly system - do wyboru),
#   wykryte pliki przenosi do kwarantanny tylko po potwierdzeniu.
# Prosi o haslo sudo (instalacja, sygnatury, skan systemu, rkhunter).
set -u
export PATH="$PATH:/usr/local/sbin:/usr/sbin:/sbin"
[ -r /etc/os-release ] && . /etc/os-release
echo "== Skan antywirusowy: ${PRETTY_NAME:-Linux} =="
bledy=0
# Log w prywatnym katalogu, nie gotowy plik w /tmp: clamscan dziala przez sudo, a ochrona
# fs.protected_regular (Ubuntu i inne) nie pozwala nawet rootowi pisac do cudzego pliku w /tmp
tmpd=$(mktemp -d /tmp/skan-av.XXXXXX) || exit 1
log="$tmpd/clamscan.log"
trap 'rm -rf "$tmpd"' EXIT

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

echo "Haslo: wpisz haslo swojego konta (sudo)"
sudo -v || { echo "BLAD: bez sudo skan nie jest mozliwy"; exit 1; }

# ------------------------------------------------ CLAMAV ---
if ! command -v clamscan >/dev/null; then
  echo
  echo "Brak ClamAV (darmowy antywirus, clamav.net)."
  case "$pm" in
    dnf) pak="clamav clamav-update" ;;
    *) pak="clamav" ;;
  esac
  # shellcheck disable=SC2086
  if pytaj "Zainstalowac ClamAV (pakiet: $pak, ok. 300 MB z sygnaturami)?"; then
    zainstaluj $pak || { echo "BLAD: instalacja ClamAV nie powiodla sie"; exit 1; }
  else
    echo "Bez ClamAV skan antywirusowy nie jest mozliwy."
  fi
fi
clam=1
command -v clamscan >/dev/null || clam=0

if [ "$clam" -eq 1 ]; then
  echo
  echo "-> Aktualizacja sygnatur (freshclam)"
  if command -v freshclam >/dev/null; then
    # Usluga clamav-freshclam blokuje baze - zatrzymaj ja na czas aktualizacji
    usluga=""
    for u in clamav-freshclam clamav-freshclam.service freshclam; do
      if systemctl is-active -q "$u" 2>/dev/null; then usluga=$u; sudo systemctl stop "$u"; break; fi
    done
    for conf in /etc/freshclam.conf /etc/clamav/freshclam.conf; do
      # Fedora i inne: przykladowy plik konfiguracyjny z linia "Example" blokuje freshclam
      if [ -f "$conf" ] && grep -q '^Example' "$conf"; then
        sudo sed -i 's/^Example/#Example/' "$conf" && echo "   wlaczono konfiguracje $conf (zakomentowano linie Example)"
      fi
    done
    sudo freshclam --stdout 2>&1 | grep -vE '^[[:space:]]*$' | tail -n 6 | sed 's/^/   /'
    [ -n "$usluga" ] && sudo systemctl start "$usluga"
  else
    echo "   brak freshclam - sygnatury moga byc nieaktualne"
  fi
  wiek=$(find /var/lib/clamav /var/lib/clamav* -maxdepth 1 -name 'daily.c[lv]d' -printf '%TY-%Tm-%Td\n' 2>/dev/null | sort | tail -1)
  [ -n "$wiek" ] && echo "   baza dzienna sygnatur z: $wiek"
  if ! find /var/lib/clamav /var/lib/clamav* -maxdepth 1 -name 'main.c[lv]d' 2>/dev/null | grep -q .; then
    echo "BLAD: brak bazy sygnatur ClamAV (freshclam nie pobral jej) - sprawdz internet"
    bledy=$((bledy+1))
    clam=0
  fi
fi

# ------------------------------------------------ SKAN ---
if [ "$clam" -eq 1 ]; then
  pobrane=$(xdg-user-dir DOWNLOAD 2>/dev/null); [ -d "${pobrane:-}" ] || pobrane="$HOME/Downloads"
  pulpit=$(xdg-user-dir DESKTOP 2>/dev/null); [ -d "${pulpit:-}" ] || pulpit="$HOME/Desktop"
  dokumenty=$(xdg-user-dir DOCUMENTS 2>/dev/null); [ -d "${dokumenty:-}" ] || dokumenty="$HOME/Documents"
  echo
  echo "Rodzaj skanu:"
  echo "  1 - szybki: Pobrane, Pulpit, Dokumenty, katalogi tymczasowe, autostart (kilka minut)"
  echo "  2 - katalog domowy: wszystkie Twoje pliki (od kilkunastu minut do godziny)"
  echo "  3 - caly system: wszystkie dyski oprocz /proc, /sys, /dev (zwykle ponad godzina)"
  echo "  0 - bez skanu ClamAV"
  printf 'Wybierz [1]: '
  read -r wyb || wyb=0
  wyb=${wyb:-1}
  # Pliki wieksze niz 100 MB sa pomijane (domyslny limit ClamAV, przyspiesza skan)
  opcje=(-r -i --no-summary --max-filesize=100M --max-scansize=400M --log="$log")
  cele=()
  case "$wyb" in
    1) for c in "$pobrane" "$pulpit" "$dokumenty" /tmp /var/tmp /dev/shm "$HOME/.config/autostart" "$HOME/.local/bin" /etc/cron.d "$HOME/.local/share/applications"; do
         [ -d "$c" ] && cele+=("$c")
       done ;;
    2) cele=("$HOME") ;;
    3) cele=(/); opcje+=(--exclude-dir='^/(proc|sys|dev|run)(/|$)' --exclude-dir='^/var/lib/clamav') ;;
    *) cele=() ;;
  esac
  if [ "${#cele[@]}" -gt 0 ]; then
    echo
    echo "-> Skanowanie: ${cele[*]}"
    echo "   (wypisywane sa tylko zainfekowane pliki; Ctrl+C przerywa)"
    s=$(date +%s)
    sudo clamscan "${opcje[@]}" "${cele[@]}"
    kod=$?
    echo "   czas: $(( ($(date +%s) - s) / 60 )) min"
    case "$kod" in
      0) echo "   Nie wykryto zagrozen" ;;
      1) ;;
      *) if [ -e "$log" ]; then
           echo "   UWAGA: clamscan zakonczyl sie kodem $kod (czesc plikow nie dala sie sprawdzic)"
         else
           echo "   BLAD: skan sie nie wykonal (clamscan kod $kod, komunikat wyzej)"
         fi ;;
    esac
    # Linie logu: "/sciezka/plik: Nazwa.Zagrozenia FOUND"
    znalezione=$(sed -n 's/: [^:]* FOUND$//p' "$log" | sort -u)
    if [ -n "$znalezione" ]; then
      n=$(printf '%s\n' "$znalezione" | wc -l)
      echo
      echo "Wykryte zagrozenia: $n"
      grep ' FOUND$' "$log" | sort -u | head -40 | sed 's/^/   /'
      kw="$HOME/Kwarantanna-$(date +%Y%m%d-%H%M)"
      if pytaj "Przeniesc te pliki do kwarantanny ($kw, bez prawa wykonywania)?"; then
        mkdir -p "$kw" && chmod 700 "$kw"
        while IFS= read -r f; do
          [ -e "$f" ] || continue
          cel="$kw/$(printf '%s' "$f" | tr '/' '_')"
          if sudo mv -- "$f" "$cel" && sudo chmod 400 "$cel" && sudo chown "$(id -u):$(id -g)" "$cel"; then
            echo "$f" >> "$kw/00-skad.txt"
          else
            echo "BLAD: nie udalo sie przeniesc $f"; bledy=$((bledy+1))
          fi
        done <<< "$znalezione"
        echo "   przeniesiono do $kw (oryginalne sciezki: 00-skad.txt)"
        echo "   Falszywy alarm? Przenies plik z powrotem recznie. Pewne zagrozenie? Usun folder."
      fi
    fi
  fi
fi

# ------------------------------------------------ RKHUNTER ---
echo
if pytaj "Wykonac test rootkitow i podejrzanych zmian w systemie (rkhunter, kilka minut)?"; then
  if ! command -v rkhunter >/dev/null; then
    if pytaj "   Brak rkhuntera. Zainstalowac pakiet rkhunter?"; then zainstaluj rkhunter; fi
  fi
  if command -v rkhunter >/dev/null; then
    # Pierwsze uruchomienie: zapamietaj stan plikow systemowych jako punkt odniesienia
    if [ ! -s /var/lib/rkhunter/db/rkhunter.dat ]; then
      echo "   pierwsze uruchomienie - zapisuje stan plikow systemowych (rkhunter --propupd)"
      sudo rkhunter --propupd >/dev/null 2>&1
    fi
    echo
    echo "-> rkhunter --check (pokazywane sa tylko ostrzezenia)"
    sudo rkhunter --check --sk --rwo --nocolors 2>&1 | sed 's/^/   /'
    echo "   Ostrzezenia rkhuntera to czesto falszywe alarmy (np. po aktualizacji pakietow)."
    echo "   Pelny log: sudo less /var/log/rkhunter.log"
  fi
fi

echo
if [ "$bledy" -eq 0 ]; then echo "== Gotowe =="; else echo "== Zakonczono z bledami: $bledy =="; fi
exit 0
