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

## Skrypty

| Skrypt | System | Opis |
|---|---|---|
| [`badusb/macos/diagnostyka-mac.txt`](badusb/macos/diagnostyka-mac.txt) | macOS | Test podzespolow Maca zalezny od wykrytego sprzetu: CPU, RAM, dyski, bateria, Wi-Fi/siec, GPU, ekran, audio, kamera, klawiatura. [Opis](src/badusb/macos/mac-hwtest/README.md) |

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
3. Dopisz skrypt do tabeli powyzej.

## Uwaga

Skrypty sa przeznaczone do uzytku na wlasnym sprzecie lub za zgoda wlasciciela.
