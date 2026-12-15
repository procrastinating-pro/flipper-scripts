# linux-hwtest – diagnostyka systemu Linux i podzespolow

Skrypt BadUSB, ktory otwiera terminal (Ctrl+Alt+T), wpisuje skompresowany skrypt
`linux_hwtest.sh`, sprawdza jego sume SHA-256 i uruchamia go. Najpierw wykrywa
sprzet, potem testuje to, co znalazl.

Gotowy plik dla Flippera: [`badusb/linux/diagnostyka-linux.txt`](../../../../badusb/linux/diagnostyka-linux.txt)

## Co sprawdza

| Obszar | Test |
|---|---|
| System | nieudane uslugi systemd, oczekujace aktualizacje (apt/dnf/pacman, Flatpak), wymagany restart, obciazenie, synchronizacja czasu NTP, skazenie jadra |
| CPU | obciazenie wszystkich watkow z weryfikacja kazdego wyniku obliczen, throttling (spadek wydajnosci, liczniki throttlingu, czestotliwosc pod obciazeniem) |
| Temperatury | CPU bez obciazenia i pod obciazeniem, najgoretsze czujniki, wentylatory (stojacy wentylator przy wysokiej temperaturze) |
| RAM | zajetosc, SWAP, test 12 wzorcow zapisu/odczytu, bledy ECC (EDAC), moduly (sudo) |
| Dyski | SMART (sudo + smartmontools): stan, zuzycie SSD, realokowane/oczekujace sektory, temperatura; zapis+odczyt z pominieciem cache (O_DIRECT) i weryfikacja kazdego bloku; wolne miejsce, inody, system plikow tylko do odczytu, bledy Btrfs |
| Bateria | kondycja, cykle, stan ladowania, limit ladowania, zasilacz |
| GPU/ekran | karty graficzne i ich sterowniki, NVIDIA (nvidia-smi), akceleracja OpenGL, podlaczone ekrany, wbudowany ekran laptopa |
| Audio | karty dzwiekowe, mikrofon, serwer dzwieku (PipeWire/PulseAudio) |
| Inne | kamera, klawiatura, gladzik/mysz, Bluetooth, Wi-Fi (sygnal, rfkill), Ethernet (predkosc lacza), router/Internet/DNS/HTTPS, USB |
| Log jadra | bledy sprzetowe MCE, PCIe AER, bledy I/O dyskow i systemow plikow, zawieszenia GPU, bledy USB, przegrzanie, OOM, brakujacy firmware |
| Stabilnosc | zapisane awarie jadra (pstore), awarie programow (coredumpctl, /var/crash), aktualizacje firmware (fwupd, tryb `-f`) |

Tryb interaktywny (`-i`, domyslny w pliku dla Flippera): pytanie o sudo, test
glosnikow (lewy/prawy kanal), martwych pikseli, kamery i wszystkich klawiszy
liter/cyfr.

## Opcje `linux_hwtest.sh`

```
-q, --quick        szybki test (~30 s)
-f, --full         pelny test (~5 min): 2 min stresu CPU, wieksze testy, fwupd
-i, --interactive  testy z udzialem uzytkownika, pytanie o sudo
-s, --sudo         uzyj sudo bez pytania (SMART, pelny log jadra, moduly RAM)
    --json         wynik w JSON
    --no-color     bez kolorow
    --no-report    bez zapisu raportu do ~/linux_hwtest_*.txt
```

Kod wyjscia: 0 = OK, 1 = uwagi, 2 = bledy krytyczne.

Bez sudo skrypt dziala, ale pomija SMART dyskow, a log jadra czyta tylko wtedy,
gdy uzytkownik jest w grupie `adm` lub `systemd-journal` (w Ubuntu pierwszy
uzytkownik jest). Haslo sudo wpisujesz sam – skrypt go nie zapisuje.

## Budowanie

```bash
./build.sh            # z opcja -i (domyslnie)
./build.sh -i -f      # pelny test interaktywny
./build.sh -i -s      # od razu z sudo, bez pytania
```

Plik dla Flippera nie uzywa heredoc: dane base64 sa wpisywane na wejscie
`base64 -d` i konczone Ctrl+D, a sprawdzenie sumy i start ida przez `bash -c`.
Dzieki temu dziala w terminalu z bash, zsh i fish.

## Wymagania i ograniczenia

- Ctrl+Alt+T musi otwierac terminal: dziala domyslnie w Ubuntu, Mincie i KDE.
  W Fedorze z GNOME, Arch itp. ustaw ten skrot samodzielnie.
- Uklad klawiatury: **US** albo **Polski (programisty)**.
- Wymaga bash, coreutils, perl (testy RAM i dysku) – sa w kazdej typowej
  dystrybucji. Dla SMART: pakiet `smartmontools`.
- Wpisywanie przez Flippera trwa kilka minut (ok. 31 tys. znakow) – nie dotykaj
  klawiatury i nie przelaczaj okien w tym czasie.
- Nie zastapi testow offline: pelny test RAM to memtest86+ (menu GRUB), pelny
  test powierzchni dysku to `sudo smartctl -t long /dev/<dysk>`.
- W maszynie wirtualnej SMART, temperatury i bateria sa niedostepne.
