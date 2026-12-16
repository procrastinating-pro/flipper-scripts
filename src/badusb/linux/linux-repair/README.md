# linux-repair – naprawa systemu Linux

Skrypt BadUSB, ktory otwiera terminal (Ctrl+Alt+T), wpisuje skompresowany
skrypt `linux_repair.sh` do `~/linux_repair.sh`, sprawdza jego sume SHA-256, uruchamia go i
usuwa po zakonczeniu. Haslo sudo wpisujesz sam, gdy terminal o nie poprosi.

Gotowy plik dla Flippera: [`badusb/linux/naprawa-linux.txt`](../../../../badusb/linux/naprawa-linux.txt)

## Co robi

| Krok | Debian/Ubuntu | Fedora | Arch | openSUSE |
|---|---|---|---|---|
| Przerwane operacje | `dpkg --configure -a`, `apt-get -f install`, `dpkg --audit` | `dnf check` | usuniecie pozostalej blokady `db.lck` (po potwierdzeniu), `pacman -Dk` | `zypper verify` |
| Pliki pakietow | `debsums -c` | `rpm -Va` | `pacman -Qkk` | `rpm -Va` |
| Ponowna instalacja zmienionych pakietow | `apt-get install --reinstall` | `dnf reinstall` | `pacman -S` | `zypper install -f` |

Ponowna instalacja tylko **po potwierdzeniu**; pliki konfiguracyjne (`/etc`) sa pomijane.
Na systemach rpm-ostree (Silverblue, Kinoite) skrypt pokazuje wdrozenia i podpowiada `rpm-ostree rollback`.

Dalej, na kazdym systemie:

| Krok | Co |
|---|---|
| Wolne miejsce | ostrzezenie, gdy `/` jest zapelniony w 95% |
| System plikow | bledy ext4 / Btrfs / XFS i I/O w dzienniku jadra; stan ext4 (`tune2fs`) z instrukcja pelnego sprawdzenia przy starcie (`fsck.mode=force`); na Btrfs `btrfs device stats` i `btrfs scrub` **po potwierdzeniu** |
| SMART | `smartctl -H` dla kazdego dysku |
| Uslugi | `systemctl --failed` z ostatnimi liniami dziennika; ponowne uruchomienie **po potwierdzeniu** |
| Flatpak | `flatpak repair` |

### Instalowane po potwierdzeniu

- `debsums` (Debian/Ubuntu) – sprawdzanie plikow pakietow,
- `smartmontools` – stan dyskow SMART.

## Budowanie

```bash
./build.sh
```

Wspolny generator dla Linuxa: [`../sh-payload.sh`](../sh-payload.sh).

## Wymagania i ograniczenia

- Skrot **Ctrl+Alt+T** musi otwierac terminal (w niektorych srodowiskach trzeba go ustawic).
- Uklad klawiatury: **US** albo **Polski (programisty)**.
- Obslugiwane menedzery pakietow: apt, dnf, pacman, zypper, apk; systemy rpm-ostree czesciowo.
- Dysku systemowego ext4 nie da sie naprawic w trakcie pracy – skrypt podaje, jak wymusic
  sprawdzenie przy starcie.
