# linux-snapshot – migawka systemu Linux

Skrypt BadUSB, ktory otwiera terminal (Ctrl+Alt+T), wpisuje skompresowany
skrypt `linux_snapshot.sh` do `~/linux_snapshot.sh`, sprawdza jego sume SHA-256, uruchamia go i
usuwa po zakonczeniu. Haslo sudo wpisujesz sam, gdy terminal o nie poprosi.

Gotowy plik dla Flippera: [`badusb/linux/migawka-linux.txt`](../../../../badusb/linux/migawka-linux.txt)

## Co robi

Odpowiednik punktu przywracania z Windowsa – warto uruchomic przed aktualizacja, instalacja
sterownikow albo naprawa. Skrypt wybiera narzedzie, ktore jest w systemie:

| System | Co robi |
|---|---|
| rpm-ostree (Silverblue, Kinoite) | pokazuje wdrozenia i po potwierdzeniu przypina biezace (`ostree admin pin 0`) |
| Snapper z konfiguracja `root` (openSUSE, czesto Btrfs) | `snapper create --cleanup-algorithm number` z Twoim opisem |
| Timeshift (Ubuntu, Mint, Fedora, Arch...) | `timeshift --create --tags O`; gdy nie jest skonfigurowany – po potwierdzeniu ustawienia domyslne (Btrfs: tryb BTRFS, inaczej RSYNC na dysku systemowym) |
| brak narzedzia | proponuje **instalacje Timeshift** (na openSUSE podpowiada Snappera) |

Opis migawki podajesz sam (Enter = `Migawka reczna <data i godzina>`). Skrypt sprawdza, ze
migawka powstala, pokazuje ostatnie migawki i podpowiada, jak przywrocic system.

### Instalowane po potwierdzeniu

- `timeshift` – gdy nie ma Timeshift ani Snappera.

## Budowanie

```bash
./build.sh
```

Wspolny generator dla Linuxa: [`../sh-payload.sh`](../sh-payload.sh).

## Wymagania i ograniczenia

- Skrot **Ctrl+Alt+T** musi otwierac terminal (w niektorych srodowiskach trzeba go ustawic).
- Uklad klawiatury: **US** albo **Polski (programisty)**.
- Obslugiwane menedzery pakietow: apt, dnf, pacman, zypper, apk; systemy rpm-ostree czesciowo.
- Migawki nie obejmuja katalogu domowego – to nie jest kopia zapasowa Twoich plikow.
- Tryb RSYNC na ext4: pierwsza migawka trwa kilka–kilkanascie minut i zajmuje kilka–kilkanascie
  GB. Lepiej trzymac ja na innym dysku (Timeshift > Ustawienia > Lokalizacja).
- Alpine: brak Timeshift w repozytoriach – skrypt tylko o tym informuje.
