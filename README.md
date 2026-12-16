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
| macOS | Spotlight (Cmd+Spacja) -> Terminal | ABC / U.S. / Polski Pro | aktualizacja prosi o haslo sudo – wpisujesz je sam |
| Linux | Ctrl+Alt+T (w niektorych srodowiskach trzeba ustawic ten skrot) | US / Polski (programisty) | aktualizacja i czesc diagnostyki prosza o haslo sudo |
| Windows | Win+R -> `powershell` | Polski (programisty) / US | aktualizacja, sprzatanie, naprawa, resety sieci i Windows Update, skan antywirusowy, punkt przywracania (opcjonalnie diagnostyka i raporty) prosza o administratora oknem UAC – potwierdzasz sam |

Dluzsze skrypty (diagnostyka) sa wpisywane jako skompresowane dane base64,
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

### Linux

| Skrypt | Typ | Co robi | Plik |
|---|---|---|---|
| **[Diagnostyka](src/badusb/linux/linux-hwtest/README.md)** | BadUSB | Uslugi, aktualizacje, CPU z temperaturami, RAM, dyski/SMART, bateria, GPU, ekrany, audio, kamera, sieci, log jadra (MCE, bledy I/O). | [`diagnostyka-linux.txt`](badusb/linux/diagnostyka-linux.txt) |
| **[Aktualizacja](src/badusb/linux/linux-update/README.md)** | BadUSB | Wykrywa apt/dnf/rpm-ostree/pacman/zypper/apk, aktualizuje tez Flatpak i Snap, informuje o potrzebie restartu. | [`aktualizacja-linux.txt`](badusb/linux/aktualizacja-linux.txt) |
| **[Sprzatanie](src/badusb/linux/linux-cleanup/README.md)** | BadUSB | Cache i nieuzywane pakiety (apt/dnf/rpm-ostree/pacman/zypper), stare logi, nieuzywane Flatpaki i stare wersje Snapow, miniatury; kosz po potwierdzeniu; podsumowanie zwolnionego miejsca. | [`sprzatanie-linux.txt`](badusb/linux/sprzatanie-linux.txt) |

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
   - macOS / Linux, dlugi skrypt: wzoruj sie na `mac-hwtest` lub `linux-hwtest`
     (gzip + base64 + suma SHA-256).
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
