# Flipper Zero – przydatne skrypty

Zbior skryptow dla Flipper Zero. Foldery w katalogu glownym odpowiadaja folderom
na karcie SD Flippera, wiec mozna je kopiowac 1:1 (qFlipper albo czytnik kart).

## Struktura

```
badusb/            -> SD:/badusb      gotowe skrypty BadUSB (.txt)
  macos/
  windows/
  linux/
subghz/            -> SD:/subghz      nagrania Sub-GHz (.sub)
nfc/               -> SD:/nfc         (.nfc)
infrared/          -> SD:/infrared    piloty IR (.ir)
lfrfid/            -> SD:/lfrfid      (.rfid)
ibutton/           -> SD:/ibutton     (.ibtn)
src/               zrodla i generatory - NIE kopiowac na Flippera
  badusb/<system>/<nazwa>/
    build.sh       generuje plik w badusb/<system>/
    README.md      opis skryptu
  badusb/windows/ps-payload.sh   wspolny generator dla skryptow PowerShell
  badusb/linux/sh-payload.sh     wspolny generator dla dluzszych skryptow Linuxa
  badusb/macos/sh-payload.sh     wspolny generator dla dluzszych skryptow macOS
```

## Instalacja na Flipperze

Kopiujesz tylko foldery z plikami dla Flippera (`badusb/`, `subghz/`, `nfc/`,
`infrared/`, `lfrfid/`, `ibutton/`). Zawartosc folderu trafia do folderu o tej
samej nazwie w katalogu glownym karty SD, np.:

```
badusb/macos/diagnostyka-mac.txt  ->  SD:/badusb/macos/diagnostyka-mac.txt
```

Nie kopiuj `src/`, `build.sh` ani plikow `README.md` – Flipper ich nie uzywa.
Pliki `.gitkeep` sa nieszkodliwe, ale tez nie sa potrzebne.

### Sposob 1: qFlipper (przez USB)

1. Zainstaluj qFlipper: <https://flipperzero.one/update>.
2. Podlacz Flippera kablem USB (z transmisja danych) i uruchom qFlipper.
3. Otworz zakladke **File manager** (ikona folderu) i wejdz w **SD Card**.
4. Wejdz do docelowego folderu, np. `badusb`. Jesli brakuje podfolderu
   (np. `macos`), utworz go: prawy przycisk -> **New folder**.
5. Przeciagnij pliki z repo do okna qFlippera (albo prawy przycisk -> **Upload**).
6. Przed uruchomieniem skryptu zamknij qFlipper albo odlacz kabel od komputera,
   na ktorym byl uruchomiony – inaczej Bad USB moze nie przejac portu USB.

### Sposob 2: karta microSD w czytniku

1. Na Flipperze: **Settings -> Storage -> Unmount SD Card**, potem wyjmij karte
   (albo po prostu wylacz Flippera przed wyjeciem).
2. Wloz karte do czytnika w komputerze.
3. Skopiuj foldery do katalogu glownego karty, **scalajac** je z istniejacymi
   (nie zastepuj calych folderow – stracisz to, co juz jest na karcie).

   Linux/macOS (podmien sciezke na punkt montowania karty):

   ```bash
   SD=/media/$USER/FLIPPER_SD     # macOS: SD=/Volumes/FLIPPER_SD
   for d in badusb subghz nfc infrared lfrfid ibutton; do
     rsync -av --exclude=.gitkeep "$d/" "$SD/$d/"
   done
   ```

   Na macOS usun potem ukryte pliki `._*`, ktore Finder dopisuje na FAT/exFAT:

   ```bash
   dot_clean -m "$SD"
   ```

4. Odmontuj karte bezpiecznie, wloz ja z powrotem do Flippera i wlacz go.

### Uruchamianie skryptu BadUSB

1. Na Flipperze: **Menu -> Bad USB** (w niektorych firmware: **Apps -> Bad USB**).
2. Wybierz plik, np. `macos/diagnostyka-mac.txt`.
3. Podlacz Flippera do komputera docelowego i nacisnij **Run**.
4. Uklad klawiatury na komputerze docelowym musi pasowac do skryptu (patrz
   komentarze `REM` na poczatku pliku). W Bad USB mozna tez zmienic uklad
   klawiatury Flippera (strzalka w lewo / **Config** -> **Keyboard layout**).
5. Nie dotykaj klawiatury ani myszy, dopoki Flipper nie skonczy wpisywania –
   inaczej znaki trafia w inne miejsce. Najdluzej, kilka minut, wpisuja sie
   skrypty diagnostyczne.

### Wymagania na komputerze docelowym

| System | Jak Flipper otwiera terminal | Uklad klawiatury | Uprawnienia |
|---|---|---|---|
| macOS | Spotlight (Cmd+Spacja) -> Terminal | ABC / U.S. / Polski Pro | aktualizacja, naprawa, resety, test RAM i migawka prosza o haslo sudo (raporty i restart Findera opcjonalnie, naprawa App Store bez hasla) – wpisujesz je sam |
| Linux | Ctrl+Alt+T (w niektorych srodowiskach trzeba ustawic ten skrot) | US / Polski (programisty) | wiekszosc skryptow prosi o haslo sudo (diagnostyka i raporty czesciowo, reset dzwieku tylko do instalacji, restart pulpitu bez hasla) – wpisujesz je sam |
| Windows | Win+R -> `powershell` | Polski (programisty) / US | aktualizacja, sprzatanie, naprawa, resety sieci i Windows Update, skan antywirusowy, punkt przywracania, reset drukarki, test RAM, resety dzwieku i Bluetooth (opcjonalnie diagnostyka i raporty) prosza o administratora oknem UAC – potwierdzasz sam |

Dluzsze skrypty (diagnostyka, naprawa, resety, raporty, skany, migawki) sa wpisywane jako skompresowane dane base64,
zapisywane do pliku i uruchamiane dopiero po sprawdzeniu sumy SHA-256 – jesli
przy wpisywaniu zgubi sie znak, skrypt sie nie uruchomi i wypisze blad.
Krotkie skrypty (aktualizacja macOS i Linuxa) sa wpisywane zwyklym tekstem.

## Skrypty

Nazwa skryptu prowadzi do jego pelnego opisu, kolumna **Plik** – do gotowego
pliku dla Flippera.

### macOS

| Skrypt | Typ | Co robi | Plik |
|---|---|---|---|
| **[Diagnostyka](src/badusb/macos/mac-hwtest/README.md)** | BadUSB | Test podzespolow zalezny od wykrytego sprzetu: CPU, RAM, dyski, bateria, Wi-Fi/siec, GPU, ekran, audio, kamera, klawiatura. | [`diagnostyka-mac.txt`](badusb/macos/diagnostyka-mac.txt) |
| **[Aktualizacja](src/badusb/macos/mac-update/README.md)** | BadUSB | Homebrew, aplikacje z App Store (przez `mas`), poprawki macOS (bez przechodzenia na nowa wersje systemu), pytanie o restart. | [`aktualizacja-mac.txt`](badusb/macos/aktualizacja-mac.txt) |
| **[Sprzatanie](src/badusb/macos/mac-cleanup/README.md)** | BadUSB | Homebrew, dane Xcode (DerivedData, symulatory), podglad Quick Look, stare logi; cache aplikacji i kosz po potwierdzeniu; podsumowanie zwolnionego miejsca. | [`sprzatanie-mac.txt`](badusb/macos/sprzatanie-mac.txt) |
| **[Naprawa](src/badusb/macos/mac-repair/README.md)** | BadUSB | Sprawdzenie dysku na zywo i SMART, stan SIP i Gatekeepera; po potwierdzeniu: uprawnienia w katalogu domowym, baza "Otworz za pomoca", Spotlight, cache czcionek i DNS, zadania konserwacyjne; instrukcja Pierwszej pomocy w trybie odzyskiwania. | [`naprawa-mac.txt`](badusb/macos/naprawa-mac.txt) |
| **[Reset sieci](src/badusb/macos/mac-netreset/README.md)** | BadUSB | Test polaczenia, lekki reset (cache DNS, DHCP, Wi-Fi), ponowny test; pelny reset konfiguracji sieci po potwierdzeniu, z kopia na pulpicie. | [`reset-sieci-mac.txt`](badusb/macos/reset-sieci-mac.txt) |
| **[Raporty do pliku](src/badusb/macos/mac-reports/README.md)** | BadUSB | system_profiler (bez numerow seryjnych), dyski, bateria, aplikacje, autostart, procesy, siec, aktualizacje, zabezpieczenia, bledy z dziennika, raporty awarii – do folderu i ZIP-a na pulpicie. | [`raporty-mac.txt`](badusb/macos/raporty-mac.txt) |
| **[Skan antywirusowy](src/badusb/macos/mac-avscan/README.md)** | BadUSB | XProtect, Gatekeeper, autostart spoza Apple z podpisami; skan ClamAV do wyboru (instalacja ClamAV i Homebrew po potwierdzeniu); kwarantanna po potwierdzeniu. | [`skan-av-mac.txt`](badusb/macos/skan-av-mac.txt) |
| **[Migawka systemu](src/badusb/macos/mac-snapshot/README.md)** | BadUSB | Lokalna migawka APFS (tmutil) ze sprawdzeniem, stan Time Machine, pelna kopia po potwierdzeniu, instrukcja przywracania. | [`migawka-mac.txt`](badusb/macos/migawka-mac.txt) |
| **[Reset aktualizacji](src/badusb/macos/mac-updreset/README.md)** | BadUSB | Wolne miejsce, zegar, serwery Apple, katalog beta/wlasny i MDM; przywrocenie katalogu Apple po potwierdzeniu, restart uslug aktualizacji, ponowne wyszukanie. | [`reset-aktualizacji-mac.txt`](badusb/macos/reset-aktualizacji-mac.txt) |
| **[Naprawa App Store](src/badusb/macos/mac-appstore/README.md)** | BadUSB | Bez sudo. Zamkniecie App Store i procesow pobierania, cache App Store, lista aktualizacji przez `mas` (instalacja po potwierdzeniu), ponowne otwarcie. | [`naprawa-app-store-mac.txt`](badusb/macos/naprawa-app-store-mac.txt) |
| **[Restart Findera i Docka](src/badusb/macos/mac-finder/README.md)** | BadUSB | Finder, Dock, pasek menu, Centrum sterowania, Quick Look; cache ikon i uklad Launchpada po potwierdzeniu. | [`restart-findera-mac.txt`](badusb/macos/restart-findera-mac.txt) |
| **[Reset kolejki drukarki](src/badusb/macos/mac-cups/README.md)** | BadUSB | Drukarki i zadania, czyszczenie kolejki, restart CUPS, wznowienie wstrzymanych drukarek; strona testowa i pelny reset drukowania po potwierdzeniu. | [`reset-drukarki-mac.txt`](badusb/macos/reset-drukarki-mac.txt) |
| **[Test pamieci RAM](src/badusb/macos/mac-memtest/README.md)** | BadUSB | Pamiec, swap, raporty panic; test memtester (instalacja po potwierdzeniu) albo instrukcja Diagnostyki Apple. | [`test-ramu-mac.txt`](badusb/macos/test-ramu-mac.txt) |
| **[Reset dzwieku](src/badusb/macos/mac-audio/README.md)** | BadUSB | Urzadzenia, glosnosc i wyciszenie (wlaczenie po potwierdzeniu), restart Core Audio; ustawienia fabryczne audio i dzwiek testowy po potwierdzeniu. | [`reset-dzwieku-mac.txt`](badusb/macos/reset-dzwieku-mac.txt) |
| **[Reset Bluetooth](src/badusb/macos/mac-bluetooth/README.md)** | BadUSB | Stan i urzadzenia, restart bluetoothd, wylaczenie i wlaczenie (blueutil – instalacja po potwierdzeniu); usuniecie urzadzenia i pelny reset po potwierdzeniu. | [`reset-bluetooth-mac.txt`](badusb/macos/reset-bluetooth-mac.txt) |

### Linux

| Skrypt | Typ | Co robi | Plik |
|---|---|---|---|
| **[Diagnostyka](src/badusb/linux/linux-hwtest/README.md)** | BadUSB | Uslugi, aktualizacje, CPU z temperaturami, RAM, dyski/SMART, bateria, GPU, ekrany, audio, kamera, sieci, log jadra (MCE, bledy I/O). | [`diagnostyka-linux.txt`](badusb/linux/diagnostyka-linux.txt) |
| **[Aktualizacja](src/badusb/linux/linux-update/README.md)** | BadUSB | Wykrywa apt/dnf/rpm-ostree/pacman/zypper/apk, aktualizuje tez Flatpak i Snap, informuje o potrzebie restartu. | [`aktualizacja-linux.txt`](badusb/linux/aktualizacja-linux.txt) |
| **[Sprzatanie](src/badusb/linux/linux-cleanup/README.md)** | BadUSB | Cache i nieuzywane pakiety (apt/dnf/rpm-ostree/pacman/zypper), stare logi, nieuzywane Flatpaki i stare wersje Snapow, miniatury; kosz po potwierdzeniu; podsumowanie zwolnionego miejsca. | [`sprzatanie-linux.txt`](badusb/linux/sprzatanie-linux.txt) |
| **[Naprawa](src/badusb/linux/linux-repair/README.md)** | BadUSB | Przerwane instalacje (dpkg/dnf/pacman/zypper), integralnosc plikow pakietow i ich ponowna instalacja po potwierdzeniu, bledy systemu plikow, SMART, nieudane uslugi, Flatpak; brakujace debsums/smartmontools instaluje po potwierdzeniu. | [`naprawa-linux.txt`](badusb/linux/naprawa-linux.txt) |
| **[Reset sieci](src/badusb/linux/linux-netreset/README.md)** | BadUSB | Test polaczenia, lekki reset (rfkill, cache DNS i ARP, restart NetworkManagera / systemd-networkd), ponowny test; pelny reset kart (unbind/bind sterownika) po potwierdzeniu. | [`reset-sieci-linux.txt`](badusb/linux/reset-sieci-linux.txt) |
| **[Raporty do pliku](src/badusb/linux/linux-reports/README.md)** | BadUSB | System, sprzet (inxi, lspci, lsusb, sensors), dyski i SMART, pakiety, aktualizacje, uslugi, siec, bledy z dziennika i dmesg, coredumpy – do folderu i .tar.gz; brakujace narzedzia instaluje po potwierdzeniu. | [`raporty-linux.txt`](badusb/linux/raporty-linux.txt) |
| **[Skan antywirusowy](src/badusb/linux/linux-avscan/README.md)** | BadUSB | ClamAV (instalacja po potwierdzeniu), aktualizacja sygnatur, skan szybki / katalog domowy / caly system (wielowatkowo przez demona ClamAV, instalacja po potwierdzeniu), kwarantanna wybranych plikow (bez plikow z obrazow kontenerow); test rootkitow rkhunter po potwierdzeniu. | [`skan-av-linux.txt`](badusb/linux/skan-av-linux.txt) |
| **[Migawka systemu](src/badusb/linux/linux-snapshot/README.md)** | BadUSB | Snapper, Timeshift albo przypiecie wdrozenia rpm-ostree; brak narzedzia – instalacja Timeshift po potwierdzeniu; sprawdzenie, ze migawka powstala. | [`migawka-linux.txt`](badusb/linux/migawka-linux.txt) |
| **[Naprawa repozytoriow](src/badusb/linux/linux-reporeset/README.md)** | BadUSB | Zegar, miejsce, DNS; apt/dnf/pacman/zypper/apk/rpm-ostree: odswiezenie list pakietow, uszkodzone listy, klucze, mirrory (reflector – instalacja po potwierdzeniu); wylaczenie niedzialajacych repozytoriow zewnetrznych po potwierdzeniu. | [`naprawa-repozytoriow-linux.txt`](badusb/linux/naprawa-repozytoriow-linux.txt) |
| **[Naprawa centrum oprogramowania](src/badusb/linux/linux-swcenter/README.md)** | BadUSB | GNOME Software, Discover, Snap Store, Menedzer programow: cache, naprawa Flatpaka (Flathub po potwierdzeniu), PackageKit, AppStream; zawieszone operacje Snap po potwierdzeniu. | [`naprawa-centrum-oprogramowania-linux.txt`](badusb/linux/naprawa-centrum-oprogramowania-linux.txt) |
| **[Restart pulpitu](src/badusb/linux/linux-desktop/README.md)** | BadUSB | Bez sudo. Cache miniatur, ikon i menu, restart menedzera plikow i panelu (KDE, GNOME na X11, Cinnamon, XFCE, MATE, Budgie, LXQt). | [`restart-pulpitu-linux.txt`](badusb/linux/restart-pulpitu-linux.txt) |
| **[Reset kolejki drukarki](src/badusb/linux/linux-cups/README.md)** | BadUSB | CUPS (instalacja po potwierdzeniu), drukarki i zadania, czyszczenie kolejki, restart, wznowienie wstrzymanych drukarek; strona testowa po potwierdzeniu. | [`reset-drukarki-linux.txt`](badusb/linux/reset-drukarki-linux.txt) |
| **[Test pamieci RAM](src/badusb/linux/linux-memtest/README.md)** | BadUSB | Moduly RAM, bledy EDAC i MCE; memtester teraz albo memtest86+ przy nastepnym starcie (instalacja po potwierdzeniu). | [`test-ramu-linux.txt`](badusb/linux/test-ramu-linux.txt) |
| **[Reset dzwieku](src/badusb/linux/linux-audio/README.md)** | BadUSB | Karty ALSA, PipeWire/PulseAudio, glosnosc i wyciszenie, restart serwera dzwieku; pactl i firmware SOF instaluje po potwierdzeniu; ustawienia fabryczne i dzwiek testowy po potwierdzeniu. | [`reset-dzwieku-linux.txt`](badusb/linux/reset-dzwieku-linux.txt) |
| **[Reset Bluetooth](src/badusb/linux/linux-bluetooth/README.md)** | BadUSB | BlueZ (instalacja po potwierdzeniu), rfkill, adapter, restart uslugi, ponowne zaladowanie btusb; usuniecie sparowanego urzadzenia po potwierdzeniu. | [`reset-bluetooth-linux.txt`](badusb/linux/reset-bluetooth-linux.txt) |

### Windows

| Skrypt | Typ | Co robi | Plik |
|---|---|---|---|
| **[Diagnostyka](src/badusb/windows/win-hwtest/README.md)** | BadUSB | Aktualizacje, zabezpieczenia, CPU, RAM, dyski/SMART, bateria, GPU, ekrany, audio, kamera, sieci, sterowniki, dziennik zdarzen (WHEA, BSOD). | [`diagnostyka-windows.txt`](badusb/windows/diagnostyka-windows.txt) |
| **[Aktualizacja](src/badusb/windows/win-update/README.md)** | BadUSB | Prosi o administratora przez UAC. Windows Update ze sterownikami, aplikacje przez winget, Sklep Microsoft, sygnatury Defendera, pytanie o restart. | [`aktualizacja-windows.txt`](badusb/windows/aktualizacja-windows.txt) |
| **[Sprzatanie](src/badusb/windows/win-cleanup/README.md)** | BadUSB | Prosi o administratora przez UAC. Pliki tymczasowe, pobrane pliki Windows Update, Optymalizacja dostarczania, magazyn skladnikow (DISM), stare zrzuty awarii; kosz po potwierdzeniu; podsumowanie zwolnionego miejsca. | [`sprzatanie-windows.txt`](badusb/windows/sprzatanie-windows.txt) |
| **[Naprawa](src/badusb/windows/win-repair/README.md)** | BadUSB | Prosi o administratora przez UAC. Obraz systemu (DISM: skan, przy uszkodzeniach naprawa), pliki systemowe (`sfc /scannow` z wynikiem z CBS.log), skan dysku (`chkdsk /scan`); naprawa dysku przy restarcie po potwierdzeniu; pytanie o restart. | [`naprawa-windows.txt`](badusb/windows/naprawa-windows.txt) |
| **[Reset sieci](src/badusb/windows/win-netreset/README.md)** | BadUSB | Prosi o administratora przez UAC. Test polaczenia (karta, brama, DNS, internet), lekki reset (cache DNS i ARP, odnowienie DHCP, restart kart), ponowny test; pelny reset (winsock, TCP/IP) po potwierdzeniu, z zapisem konfiguracji; pytanie o restart. | [`reset-sieci-windows.txt`](badusb/windows/reset-sieci-windows.txt) |
| **[Reset Windows Update](src/badusb/windows/win-wureset/README.md)** | BadUSB | Prosi o administratora przez UAC. Ostatnie bledy aktualizacji, przywrocenie wylaczonych uslug, SoftwareDistribution i catroot2 -> `*.old`, kolejka BITS, ponowne uruchomienie uslug, test wyszukiwania aktualizacji. | [`reset-wu-windows.txt`](badusb/windows/reset-wu-windows.txt) |
| **[Skan antywirusowy](src/badusb/windows/win-avscan/README.md)** | BadUSB | Prosi o administratora przez UAC. Stan Microsoft Defendera, aktualizacja sygnatur, skan szybki / pelny / offline do wyboru, lista wykrytych zagrozen; usuwanie pozostalych po potwierdzeniu; pytanie o restart. | [`skan-av-windows.txt`](badusb/windows/skan-av-windows.txt) |
| **[Punkt przywracania](src/badusb/windows/win-restorepoint/README.md)** | BadUSB | Prosi o administratora przez UAC. Stan ochrony systemu (wlaczenie po potwierdzeniu), punkt przywracania z wlasnym opisem (takze gdy w ciagu 24 h byl juz inny), sprawdzenie, ze powstal, lista ostatnich punktow. | [`punkt-przywracania-windows.txt`](badusb/windows/punkt-przywracania-windows.txt) |
| **[Raporty do pliku](src/badusb/windows/win-reports/README.md)** | BadUSB | Prosi o administratora przez UAC (bez niego zbiera, co moze). systeminfo, msinfo32, dxdiag, dyski/SMART, sterowniki, programy, autostart, siec i Wi-Fi, aktualizacje, zabezpieczenia, bledy z dziennikow, bateria i energia, minidumpy – do folderu i ZIP-a na pulpicie. | [`raporty-windows.txt`](badusb/windows/raporty-windows.txt) |
| **[Restart Eksploratora](src/badusb/windows/win-explorer/README.md)** | BadUSB | Bez administratora. Restart Eksploratora, menu Start i wyszukiwania, odbudowa bufora ikon i miniatur. | [`restart-eksploratora-windows.txt`](badusb/windows/restart-eksploratora-windows.txt) |
| **[Naprawa Sklepu](src/badusb/windows/win-storefix/README.md)** | BadUSB | Bez administratora. Zegar, uslugi, wsreset, ponowna rejestracja Sklepu i jego skladnikow; brakujacy Sklep lub winget instaluje po potwierdzeniu; wszystkie aplikacje po potwierdzeniu. | [`naprawa-sklepu-windows.txt`](badusb/windows/naprawa-sklepu-windows.txt) |
| **[Reset kolejki drukarki](src/badusb/windows/win-spooler/README.md)** | BadUSB | Prosi o administratora przez UAC. Drukarki i zadania, czyszczenie zawieszonej kolejki, restart bufora wydruku, strona testowa po potwierdzeniu. | [`reset-drukarki-windows.txt`](badusb/windows/reset-drukarki-windows.txt) |
| **[Test pamieci RAM](src/badusb/windows/win-memtest/README.md)** | BadUSB | Prosi o administratora przez UAC. Moduly RAM, wyniki poprzednich testow z dziennika, zaplanowanie Diagnostyki pamieci przy restarcie po potwierdzeniu. | [`test-ramu-windows.txt`](badusb/windows/test-ramu-windows.txt) |
| **[Reset dzwieku](src/badusb/windows/win-audio/README.md)** | BadUSB | Prosi o administratora przez UAC. Karty i urzadzenia audio, glosnosc i wyciszenie (wlaczenie po potwierdzeniu), restart Audiosrv i AudioEndpointBuilder; ponowne wlaczenie urzadzen z bledem i dzwiek testowy po potwierdzeniu. | [`reset-dzwieku-windows.txt`](badusb/windows/reset-dzwieku-windows.txt) |
| **[Reset Bluetooth](src/badusb/windows/win-bluetooth/README.md)** | BadUSB | Prosi o administratora przez UAC. Adapter, uslugi Bluetooth (przywrocenie i restart); ponowne wlaczenie adaptera i usuniecie sparowanego urzadzenia po potwierdzeniu. | [`reset-bluetooth-windows.txt`](badusb/windows/reset-bluetooth-windows.txt) |

## Stan testow

Kazdy skrypt przechodzi przy budowaniu kontrole skladni i sprawdzenie, ze plik dla Flippera
rozpakowuje sie dokladnie do zrodla. Ponizsza tabela mowi, ktore skrypty byly **uruchomione
na prawdziwym komputerze**.

- **dziala** – uruchomiony na prawdziwym komputerze, zadzialal.
- **czesciowo** – uruchomiona tylko czesc skryptu albo znalezione bledy sa poprawione, ale po
  poprawce skrypt nie byl uruchamiany ponownie (patrz uwagi pod tabela).
- **do testu** – jeszcze nie uruchamiany na prawdziwym komputerze.

| Skrypt | Windows | macOS | Linux |
|---|---|---|---|
| Diagnostyka | dziala | dziala | dziala |
| Aktualizacja | dziala | do testu | dziala |
| Sprzatanie | do testu | do testu | dziala |
| Naprawa | dziala | do testu | do testu |
| Skan antywirusowy | dziala | do testu | czesciowo (1) |
| Reset sieci | do testu | do testu | czesciowo (2) |
| Reset Windows Update / Reset aktualizacji / Naprawa repozytoriow | do testu | do testu | dziala |
| Raporty do pliku | do testu | do testu | dziala |
| Punkt przywracania / Migawka systemu | do testu | do testu | czesciowo (3) |
| Restart Eksploratora / Findera i Docka / pulpitu | do testu | do testu | dziala |
| Naprawa Sklepu / App Store / centrum oprogramowania | do testu | do testu | do testu |
| Reset kolejki drukarki | do testu | do testu | do testu |
| Test pamieci RAM | do testu | do testu | dziala |
| Reset dzwieku | do testu | do testu | do testu |
| Reset Bluetooth | do testu | do testu | do testu |

Uwagi (Linux, Ubuntu 24.04):

1. Dziala: instalacja ClamAV i demona ClamAV po potwierdzeniu, skan wielowatkowy (skan szybki
   przerwany po 7 min), skan calego systemu na jednym rdzeniu (przerwany po 104 min).
   Poprawione: zepsute repozytorium (stare PPA) blokowalo instalacje, log skanu nie dal sie
   zapisac ani odczytac, przerwany skan konczyl sie napisem "Gotowe". Do testu: pelny skan do
   konca, kwarantanna wybranych plikow, traktowanie obrazow kontenerow.
2. Uruchomiony tylko test polaczenia (bez sudo); sam reset – do testu.
3. Ext4: instalacja Timeshift po potwierdzeniu dziala. Poprawione: Timeshift 24.01 odrzucal
   `--tags O`, przez co migawka nie powstawala; domyslne ustawienia Timeshift wlaczaly katalog
   domowy i codzienne migawki (kopia setek GB na dysk systemowy) - skrypt zapisuje teraz
   wlasne ustawienia i ostrzega o takich istniejacych. Utworzenie migawki po poprawce – do testu.

Jesli uruchomisz skrypt oznaczony "do testu", zglos wynik (dziala / blad z komunikatem) w
zakladce Issues na GitHubie.

## Rekomendowana kolejnosc

Nazwy skryptow sa wspolne dla wszystkich systemow. Ten sam krok to na kazdym systemie
odpowiedni plik, np. "migawka" to `punkt-przywracania-windows.txt`, `migawka-mac.txt`
albo `migawka-linux.txt`.

### Regularna konserwacja (np. raz w miesiacu)

1. **Diagnostyka** – sprawdz, czy nic sie nie psuje (dysk, bateria, bledy w dzienniku).
2. **Migawka / punkt przywracania** – zabezpieczenie przed aktualizacja.
3. **Aktualizacja**.
4. **Sprzatanie** – na koncu, bo usuwa tez pliki pobrane przez aktualizacje.

### Gdy cos nie dziala

1. **Diagnostyka** – zeby wiedziec, czego szukac.
2. **Raporty do pliku** – jesli pomaga Ci ktos zdalnie. Zrob je przed naprawami i sprzataniem,
   bo te usuwaja slady problemu (np. sprzatanie kasuje stare zrzuty awarii).
3. **Migawka / punkt przywracania** – przed kazda zmiana w systemie.
4. Skrypt pasujacy do objawu (tabela nizej).
5. **Aktualizacja** – czesto sama usuwa przyczyne; po naprawie uruchom ja ponownie.
6. **Diagnostyka** jeszcze raz – zeby sprawdzic, czy problem zniknal.

| Objaw | Skrypty w tej kolejnosci |
|---|---|
| Brak internetu, strony sie nie laduja | Reset sieci |
| Podejrzenie wirusa: reklamy, obce programy, dziwne zachowanie przegladarki | Skan antywirusowy -> Aktualizacja -> Skan antywirusowy (pelny) |
| Niebieskie ekrany, losowe zawieszenia i restarty (Windows) | Test pamieci RAM -> Naprawa -> Aktualizacja |
| Losowe zawieszenia, awarie jadra (kernel panic), restarty (macOS, Linux) | Test pamieci RAM -> Naprawa -> Aktualizacja |
| Bledy systemu, programy sie nie uruchamiaja, uszkodzone pliki | Skan antywirusowy -> Naprawa |
| Aktualizacje Windows koncza sie bledem lub wisza | Reset sieci (jesli sa problemy z internetem) -> Reset Windows Update -> Naprawa -> Aktualizacja |
| Aktualizacje macOS sie nie pobieraja lub wisza | Reset sieci (jesli sa problemy z internetem) -> Reset aktualizacji -> Aktualizacja |
| Aktualizacja lub instalacja pakietow konczy sie bledem (Linux) | Reset sieci (jesli sa problemy z internetem) -> Naprawa repozytoriow -> Naprawa -> Aktualizacja |
| Naprawa (DISM) zglasza brak plikow zrodlowych (Windows) | Reset sieci -> Reset Windows Update -> Naprawa |
| Sklep Microsoft lub aplikacje sie nie otwieraja | Naprawa Sklepu -> (gdy dalej zle) Reset Windows Update -> Naprawa |
| App Store nie pobiera aplikacji (macOS) | Naprawa App Store -> (gdy dalej zle) Reset aktualizacji |
| Centrum oprogramowania nie dziala (Linux) | Naprawa centrum oprogramowania -> (gdy dalej zle) Naprawa repozytoriow |
| Zawieszony pasek zadan, menu Start, zle ikony (Windows) | Restart Eksploratora -> (gdy wraca) Naprawa |
| Zawieszony Finder, Dock lub pasek menu, zle ikony (macOS) | Restart Findera i Docka -> (gdy wraca) Naprawa |
| Zawieszony panel lub pulpit, zle ikony (Linux) | Restart pulpitu -> (gdy wraca) Aktualizacja -> Naprawa |
| Wydruk wisi w kolejce | Reset kolejki drukarki |
| Brak dzwieku | Reset dzwieku -> (gdy system nie widzi karty) Aktualizacja -> Diagnostyka |
| Bluetooth nie dziala, urzadzenie nie chce sie polaczyc | Reset Bluetooth (z usunieciem i ponownym sparowaniem urzadzenia) |
| Sluchawki Bluetooth polaczone, ale bez dzwieku | Reset Bluetooth -> Reset dzwieku |
| Malo miejsca na dysku | Sprzatanie |
| Wolny komputer | Diagnostyka -> Skan antywirusowy -> Sprzatanie -> Aktualizacja |

Zasady, z ktorych wynika ta kolejnosc:

- **Najpierw sprawdzaj, potem zmieniaj.** Diagnostyka i raporty niczego nie zmieniaja, wiec
  zawsze ida pierwsze.
- **Migawka przed naprawa.** Naprawa, resety i sprzatanie zmieniaja system. Migawka pozwala to
  cofnac.
- **Sprzet przed oprogramowaniem.** Uszkodzona pamiec RAM albo dysk psuja pliki na nowo, wiec
  przy niebieskich ekranach najpierw test RAM i SMART (diagnostyka), potem naprawa.
- **Wirus przed naprawa.** Zlosliwe oprogramowanie moze ponownie zepsuc naprawione pliki.
- **Na Windowsie siec i Windows Update przed DISM.** Naprawa obrazu systemu pobiera pliki z
  Windows Update, wiec musi on dzialac.
- **Restart po naprawie.** Jesli skrypt prosi o restart, zrob go przed nastepnym skryptem.

## Budowanie

Pliki w `badusb/` sa generowane ze zrodel w `src/`. Po zmianie zrodla:

```bash
./build.sh            # przebudowuje wszystkie skrypty
```

## Dodawanie nowego skryptu

1. Prosty skrypt BadUSB – wrzuc plik `.txt` bezposrednio do `badusb/<system>/`.
2. Skrypt generowany (np. dluzszy program wpisywany przez Flippera) – utworz
   `src/badusb/<system>/<nazwa>/` z plikiem `build.sh`, ktory zapisuje wynik
   do `badusb/<system>/`, i README.md z opisem.
   - macOS / Linux, krotki skrypt: wzoruj sie na `linux-update` lub `mac-update`
     (wpisywanie zwyklym tekstem; bez znaku `!` i tabulatorow).
   - macOS / Linux, dlugi skrypt: w `build.sh` wywolaj `sh_payload` z
     `src/badusb/<system>/sh-payload.sh` (gzip + base64 + suma SHA-256, patrz
     `linux-repair/build.sh`). Skrypty macOS musza dzialac z `/bin/bash` 3.2.
   - Brakujace programy: skrypt pyta (`[t/N]`) i dopiero wtedy instaluje je
     menedzerem pakietow systemu (macOS: Homebrew).
   - Windows: w `build.sh` wywolaj `ps_payload` z `src/badusb/windows/ps-payload.sh`
     (patrz `win-update/build.sh`). Skrypt `.ps1` musi byc w samym ASCII.
3. Dopisz skrypt do tabeli swojego systemu w sekcji **Skrypty** (typ: BadUSB, Sub-GHz,
   NFC, Infrared, RFID, iButton).

## Wsparcie

Jesli skrypty Ci sie przydaly, mozesz wesprzec projekt przez
[GitHub Sponsors](https://github.com/sponsors/procrastinating-pro).

## Uwaga

Skrypty sa przeznaczone do uzytku na wlasnym sprzecie lub za zgoda wlasciciela.

## Licencja

[MIT](LICENSE) – mozesz uzywac, zmieniac i rozpowszechniac skrypty (takze
komercyjnie), zachowujac informacje o autorze i licencji. Skrypty sa
udostepniane bez gwarancji.
