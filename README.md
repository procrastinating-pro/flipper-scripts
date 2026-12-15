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

## Skrypty

| Skrypt | Typ | System | Opis |
|---|---|---|---|
| [`badusb/macos/aktualizacja-mac.txt`](badusb/macos/aktualizacja-mac.txt) | BadUSB | macOS | Aktualizacja: Homebrew, aplikacje z App Store (przez `mas`), poprawki macOS (bez przechodzenia na nowa wersje systemu), pytanie o restart. [Opis](src/badusb/macos/mac-update/README.md) |
| [`badusb/macos/diagnostyka-mac.txt`](badusb/macos/diagnostyka-mac.txt) | BadUSB | macOS | Test podzespolow Maca zalezny od wykrytego sprzetu: CPU, RAM, dyski, bateria, Wi-Fi/siec, GPU, ekran, audio, kamera, klawiatura. [Opis](src/badusb/macos/mac-hwtest/README.md) |
| [`badusb/linux/aktualizacja-linux.txt`](badusb/linux/aktualizacja-linux.txt) | BadUSB | Linux | Aktualizacja systemu: wykrywa apt/dnf/rpm-ostree/pacman/zypper/apk, aktualizuje tez Flatpak i Snap, informuje o potrzebie restartu. [Opis](src/badusb/linux/linux-update/README.md) |
| [`badusb/linux/diagnostyka-linux.txt`](badusb/linux/diagnostyka-linux.txt) | BadUSB | Linux | Diagnostyka systemu i podzespolow: uslugi, aktualizacje, CPU z temperaturami, RAM, dyski/SMART, bateria, GPU, ekrany, audio, kamera, sieci, log jadra (MCE, bledy I/O). [Opis](src/badusb/linux/linux-hwtest/README.md) |
| [`badusb/windows/aktualizacja-windows.txt`](badusb/windows/aktualizacja-windows.txt) | BadUSB | Windows | Aktualizacja systemu (prosi o administratora przez UAC): Windows Update ze sterownikami, aplikacje przez winget, Sklep Microsoft, sygnatury Defendera, pytanie o restart. [Opis](src/badusb/windows/win-update/README.md) |
| [`badusb/windows/diagnostyka-windows.txt`](badusb/windows/diagnostyka-windows.txt) | BadUSB | Windows | Diagnostyka systemu i podzespolow: aktualizacje, zabezpieczenia, CPU, RAM, dyski/SMART, bateria, GPU, ekrany, audio, kamera, sieci, sterowniki, dziennik zdarzen (WHEA, BSOD). [Opis](src/badusb/windows/win-hwtest/README.md) |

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
3. Dopisz skrypt do tabeli powyzej (typ: BadUSB, Sub-GHz, NFC, Infrared, RFID, iButton).

## Uwaga

Skrypty sa przeznaczone do uzytku na wlasnym sprzecie lub za zgoda wlasciciela.
