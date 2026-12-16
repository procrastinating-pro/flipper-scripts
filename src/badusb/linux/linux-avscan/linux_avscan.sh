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
podsum=""
# Log w prywatnym katalogu, nie gotowy plik w /tmp: clamscan dziala przez sudo, a ochrona
# fs.protected_regular (Ubuntu i inne) nie pozwala nawet rootowi pisac do cudzego pliku w /tmp
tmpd=$(mktemp -d /tmp/skan-av.XXXXXX) || exit 1
log="$tmpd/clamscan.log"
# Demon ClamAV uruchomiony tylko na czas skanu - zatrzymaj go tez po Ctrl+C
clamd_stop=""
sprzatnij() { [ -n "$clamd_stop" ] && sudo systemctl stop "$clamd_stop" 2>/dev/null; rm -rf "$tmpd"; }
trap sprzatnij EXIT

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

# Demon ClamAV (clamd) do skanu wielowatkowego. Zwraca 0, gdy demon odpowiada; ustawia $kconf
# (konfiguracja klienta clamdscan z wykluczeniami) i $clamd_stop (usluga do zatrzymania po skanie).
przygotuj_clamd() {
  local usl="" u cconf="" c sock pak=""
  watki=1
  znajdz_usl() {
    usl=""
    for u in clamav-daemon clamd@scan clamd; do systemctl cat "$u" >/dev/null 2>&1 && { usl=$u; return 0; }; done
    return 1
  }
  if ! command -v clamdscan >/dev/null || ! znajdz_usl; then
    case "$pm" in
      apt) pak="clamav-daemon" ;;
      dnf) pak="clamd" ;;
      zypper) pak="clamav" ;;
    esac
    if [ -z "$pak" ]; then echo "   brak demona ClamAV (clamd) - skan na 1 rdzeniu"; return 1; fi
    echo
    echo "Skan na $rdzenie rdzeniach wymaga demona ClamAV (pakiet: $pak). Bez niego skan uzywa 1 rdzenia."
    pytaj "Zainstalowac go?" || return 1
    zainstaluj "$pak" || return 1
    if znajdz_usl; then
      # Demon zajmuje ok. 1 GB RAM - nie zostawiaj go wlaczonego przy starcie systemu
      sudo systemctl disable --now "$usl" >/dev/null 2>&1
      echo "   zainstalowany; dziala tylko w trakcie skanu (autostart wylaczony)"
    fi
  fi
  znajdz_usl || { echo "   nie znaleziono uslugi demona ClamAV - skan na 1 rdzeniu"; return 1; }
  for c in /etc/clamav/clamd.conf /etc/clamd.d/scan.conf /etc/clamd.conf; do [ -f "$c" ] && { cconf=$c; break; }; done
  [ -n "$cconf" ] || { echo "   brak konfiguracji demona ClamAV - skan na 1 rdzeniu"; return 1; }
  # Fedora / Arch: przykladowa konfiguracja (linia Example, gniazdo zakomentowane) - wlacz ja
  if grep -q '^Example' "$cconf"; then
    sudo sed -i 's/^Example/#Example/' "$cconf" && echo "   wlaczono konfiguracje $cconf (zakomentowano linie Example)"
  fi
  if ! grep -q '^LocalSocket ' "$cconf" && grep -q '^#LocalSocket ' "$cconf"; then
    sudo sed -i '0,/^#LocalSocket /s//LocalSocket /' "$cconf" && echo "   wlaczono gniazdo demona w $cconf"
  fi
  sock=$(awk '$1 == "LocalSocket" { print $2 }' "$cconf" | tail -1)
  [ -n "$sock" ] || { echo "   demon ClamAV nie ma gniazda (LocalSocket w $cconf) - skan na 1 rdzeniu"; return 1; }
  # Rownolegle skanuje tyle plikow, ile pozwala MaxThreads demona (domyslnie 10)
  watki=$(awk '$1 == "MaxThreads" { print $2 }' "$cconf" | tail -1); watki=${watki:-10}
  [ "$watki" -gt "$rdzenie" ] && watki=$rdzenie
  kconf="$tmpd/clamdscan.conf"
  printf 'LocalSocket %s\n' "$sock" > "$kconf"
  # Wykluczenia tylko przy skanie calego systemu (skan szybki sprawdza tez /dev/shm)
  [ "$wyb" = 3 ] && printf 'ExcludePath ^/(proc|sys|dev|run)(/|$)\nExcludePath ^/var/lib/clamav\n' >> "$kconf"
  if ! systemctl is-active -q "$usl"; then
    echo "   uruchamianie demona ClamAV (wczytywanie sygnatur, do 2 minut)..."
    sudo systemctl start "$usl" || { echo "   nie udalo sie uruchomic $usl - skan na 1 rdzeniu"; return 1; }
    clamd_stop=$usl
  fi
  for c in $(seq 60); do
    sudo clamdscan -c "$kconf" --ping=1 >/dev/null 2>&1 && return 0
    sleep 2
  done
  echo "   demon ClamAV nie odpowiada - skan na 1 rdzeniu"
  [ -n "$clamd_stop" ] && sudo systemctl stop "$clamd_stop" 2>/dev/null; clamd_stop=""
  return 1
}

# ------------------------------------------------ SKAN ---
if [ "$clam" -eq 1 ]; then
  pobrane=$(xdg-user-dir DOWNLOAD 2>/dev/null); [ -d "${pobrane:-}" ] || pobrane="$HOME/Downloads"
  pulpit=$(xdg-user-dir DESKTOP 2>/dev/null); [ -d "${pulpit:-}" ] || pulpit="$HOME/Desktop"
  dokumenty=$(xdg-user-dir DOCUMENTS 2>/dev/null); [ -d "${dokumenty:-}" ] || dokumenty="$HOME/Documents"
  echo
  echo "Rodzaj skanu:"
  echo "  1 - szybki: Pobrane, Pulpit, Dokumenty, katalogi tymczasowe, autostart (kilka minut)"
  echo "  (wszystkie skany wielowatkowo przez demona ClamAV, jesli jest albo zgodzisz sie go zainstalowac)"
  echo "  2 - katalog domowy: wszystkie Twoje pliki (od kilkunastu minut do godziny)"
  echo "  3 - caly system: wszystkie dyski oprocz /proc, /sys, /dev (na 1 rdzeniu ponad godzina, wielowatkowo kilka razy krocej)"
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
  # clamscan uzywa jednego rdzenia. Wiele watkow daje tylko demon clamd (clamdscan --multiscan) -
  # kilka razy szybciej przy kazdym rodzaju skanu (uruchomienie demona: do 2 minut).
  wielo=0; watki=1; kconf=""
  rdzenie=$(nproc 2>/dev/null || echo 1)
  ram=$(awk '/MemAvailable/ { print int($2 / 1024) }' /proc/meminfo)
  if [ "${#cele[@]}" -gt 0 ] && [ "$rdzenie" -gt 1 ]; then
    if [ "${ram:-0}" -lt 2000 ]; then
      echo "   za malo wolnej pamieci na demona ClamAV (potrzeba ok. 2 GB) - skan na 1 rdzeniu"
    else
      przygotuj_clamd && wielo=1
    fi
  fi

  if [ "${#cele[@]}" -gt 0 ]; then
    echo
    echo "-> Skanowanie: ${cele[*]}"
    echo "   (wypisywane sa tylko zainfekowane pliki; Ctrl+C przerywa)"
    s=$(date +%s)
    if [ "$wielo" -eq 1 ]; then
      echo "   (skan wielowatkowy: $watki watkow, demon ClamAV)"
      sudo clamdscan -c "$kconf" --multiscan --fdpass -i --no-summary --log="$log" "${cele[@]}"
      kod=$?
    else
      echo "   (skan na 1 rdzeniu)"
      sudo clamscan "${opcje[@]}" "${cele[@]}"
      kod=$?
    fi
    # Demon byl potrzebny tylko do skanu
    if [ -n "$clamd_stop" ]; then sudo systemctl stop "$clamd_stop" 2>/dev/null; clamd_stop=""; fi
    # Log tworzy clamscan jako root - oddaj go uzytkownikowi, zeby dalo sie go odczytac
    [ -e "$log" ] && sudo chown "$(id -u):$(id -g)" "$log" 2>/dev/null
    echo "   czas: $(( ($(date +%s) - s) / 60 )) min"
    case "$kod" in
      0) echo "   Nie wykryto zagrozen" ;;
      1) ;;
      130|143) echo "   Skan PRZERWANY (Ctrl+C) - ponizej wyniki tylko z przeskanowanej czesci"
               podsum="$podsum
   Skan przerwany przed koncem - nie wszystkie pliki zostaly sprawdzone." ;;
      *) if [ -e "$log" ]; then
           echo "   UWAGA: clamscan zakonczyl sie kodem $kod - czesc plikow nie dala sie sprawdzic"
           echo "   (bledy odczytu plikow albo blad samego ClamAV - komunikaty wyzej; skan doszedl do konca)"
         else
           echo "   BLAD: skan sie nie wykonal (clamscan kod $kod, komunikat wyzej)"; bledy=$((bledy+1))
         fi ;;
    esac
    # Linie logu: "/sciezka/plik: Nazwa.Zagrozenia FOUND"
    znalezione=""
    if [ -e "$log" ]; then
      if [ -r "$log" ]; then
        znalezione=$(sed -n 's/: [^:]* FOUND$//p' "$log" | sort -u)
      else
        echo "   BLAD: nie mozna odczytac logu skanu - lista wykrytych plikow jest tylko wyzej"; bledy=$((bledy+1))
      fi
    fi
    if [ -n "$znalezione" ]; then
      n=$(printf '%s\n' "$znalezione" | wc -l)
      # Pliki w magazynach obrazow kontenerow nie trafiaja do kwarantanny: przeniesienie
      # uszkodziloby obraz, a trafienia to zwykle reguly YARA / sygnatury narzedzi bezpieczenstwa
      kontener=(); pliki=()
      while IFS= read -r f; do
        case "$f" in
          /var/lib/containerd/*|/var/lib/docker/*|/var/lib/containers/*|"$HOME"/.local/share/containers/*) kontener+=("$f") ;;
          *) pliki+=("$f") ;;
        esac
      done <<< "$znalezione"
      opis() { awk -v f="$1: " 'index($0, f) == 1 && / FOUND$/ { s = substr($0, length(f) + 1); sub(/ FOUND$/, "", s); print s; exit }' "$log"; }
      echo
      echo "Wykryte zagrozenia: $n"
      if [ "${#kontener[@]}" -gt 0 ]; then
        echo
        echo "W obrazach kontenerow (Docker / containerd / Podman): ${#kontener[@]}"
        for f in "${kontener[@]}"; do echo "   $f: $(opis "$f")"; done
        echo "   To pliki wewnatrz obrazow kontenerow - nie sa przenoszone, bo uszkodziloby to obraz."
        echo "   Czesto to falszywe alarmy: reguly YARA albo sygnatury w obrazach narzedzi bezpieczenstwa."
        echo "   Ktory to obraz: docker images (albo: sudo ctr -n moby images ls); niepotrzebny usun: docker rmi NAZWA"
      fi
      p=0
      if [ "${#pliki[@]}" -gt 0 ]; then
        echo
        echo "Pozostale pliki: ${#pliki[@]}"
        i=0
        for f in "${pliki[@]}"; do i=$((i+1)); echo "   $i) $f: $(opis "$f")"; done
        kw="$HOME/Kwarantanna-$(date +%Y%m%d-%H%M)"
        echo
        echo "Kwarantanna: plik trafia do $kw bez prawa wykonywania (mozna go przywrocic)."
        echo "Przenos tylko pliki, ktorych nie znasz - np. reguly antywirusowe czy narzedzia do testow to czesto falszywe alarmy."
        printf 'Numery plikow do kwarantanny (np. 1 3; w = wszystkie; Enter = zadne): '
        read -r wybor || wybor=""
        wybrane=()
        if [ "$wybor" = w ] || [ "$wybor" = W ]; then
          wybrane=("${pliki[@]}")
        else
          read -ra nry <<< "$wybor"
          for x in ${nry[@]+"${nry[@]}"}; do
            case "$x" in *[!0-9]*) echo "   pomijam '$x' (to nie numer)"; continue ;; esac
            if [ "$x" -ge 1 ] && [ "$x" -le "${#pliki[@]}" ]; then wybrane+=("${pliki[$((x-1))]}")
            else echo "   pomijam $x (nie ma takiego numeru)"; fi
          done
        fi
        if [ "${#wybrane[@]}" -gt 0 ]; then
          mkdir -p "$kw" && chmod 700 "$kw"
          for f in "${wybrane[@]}"; do
            [ -e "$f" ] || continue
            cel="$kw/$(printf '%s' "$f" | tr '/' '_')"
            if sudo mv -- "$f" "$cel" && sudo chmod 400 "$cel" && sudo chown "$(id -u):$(id -g)" "$cel"; then
              echo "$f" >> "$kw/00-skad.txt"; p=$((p+1)); echo "   przeniesiony: $f"
            else
              echo "BLAD: nie udalo sie przeniesc $f"; bledy=$((bledy+1))
            fi
          done
          echo "   kwarantanna: $kw (oryginalne sciezki: 00-skad.txt)"
          echo "   Falszywy alarm? Przenies plik z powrotem recznie. Pewne zagrozenie? Usun folder."
        fi
      fi
      podsum="$podsum
   ClamAV: wykryto $n"
      [ "${#kontener[@]}" -gt 0 ] && podsum="$podsum
     w obrazach kontenerow: ${#kontener[@]} (nie przenoszone)"
      [ "${#pliki[@]}" -gt 0 ] && podsum="$podsum
     pozostale: ${#pliki[@]}, przeniesione do kwarantanny: $p$([ "$p" -gt 0 ] && echo " ($kw)")"
    elif [ "$kod" -eq 0 ]; then
      podsum="$podsum
   ClamAV: nie wykryto zagrozen"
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
if [ "$bledy" -gt 0 ]; then echo "== Zakonczono z bledami: $bledy =="
elif printf '%s' "$podsum" | grep -q przerwany; then echo "== Zakonczono: skan NIEPELNY (przerwany) =="
else echo "== Gotowe =="; fi
[ -n "$podsum" ] && printf 'Podsumowanie:%s\n' "$podsum"
exit 0
