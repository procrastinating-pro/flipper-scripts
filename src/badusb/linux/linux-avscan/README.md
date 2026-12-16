# linux-avscan – skan antywirusowy Linux (ClamAV, rkhunter)

Skrypt BadUSB, ktory otwiera terminal (Ctrl+Alt+T), wpisuje skompresowany
skrypt `linux_avscan.sh` do `~/linux_avscan.sh`, sprawdza jego sume SHA-256, uruchamia go i
usuwa po zakonczeniu. Haslo sudo wpisujesz sam, gdy terminal o nie poprosi.

Gotowy plik dla Flippera: [`badusb/linux/skan-av-linux.txt`](../../../../badusb/linux/skan-av-linux.txt)

## Co robi

| Krok | Co |
|---|---|
| Instalacja | brak ClamAV – **instalacja po potwierdzeniu** (`clamav`; na Fedorze tez `clamav-update`) |
| Sygnatury | `freshclam` (na czas aktualizacji zatrzymuje usluge `clamav-freshclam`; gdy konfiguracja ma linie `Example`, zakomentowuje ja); data bazy sygnatur |
| Wybor skanu | `1` szybki (Pobrane, Pulpit, Dokumenty, `/tmp`, `/var/tmp`, `/dev/shm`, autostart; domyslny – Enter), `2` katalog domowy, `3` caly system (bez `/proc`, `/sys`, `/dev`, `/run`), `0` bez skanu |
| Skan | `clamscan -r -i` jako root; pliki powyzej 100 MB sa pomijane |
| Wynik | lista wykrytych plikow i nazw zagrozen |
| Kwarantanna | przeniesienie wykrytych plikow do `~/Kwarantanna-<data>` (bez prawa wykonywania, z lista oryginalnych sciezek) – **tylko po potwierdzeniu** |
| rkhunter | test rootkitow i podejrzanych zmian w plikach systemowych – **po potwierdzeniu**; brak rkhuntera – instalacja po potwierdzeniu; przy pierwszym uruchomieniu zapisuje stan plikow (`--propupd`) |

### Instalowane po potwierdzeniu

- `clamav` (+ `clamav-update` na Fedorze) – ok. 300 MB z sygnaturami,
- `rkhunter`.

## Budowanie

```bash
./build.sh
```

Wspolny generator dla Linuxa: [`../sh-payload.sh`](../sh-payload.sh).

## Wymagania i ograniczenia

- Skrot **Ctrl+Alt+T** musi otwierac terminal (w niektorych srodowiskach trzeba go ustawic).
- Uklad klawiatury: **US** albo **Polski (programisty)**.
- Obslugiwane menedzery pakietow: apt, dnf, pacman, zypper, apk; systemy rpm-ostree czesciowo.
- Skan calego systemu zwykle trwa ponad godzine (ClamAV skanuje jednym watkiem).
- Ostrzezenia rkhuntera to czesto falszywe alarmy (np. po aktualizacji pakietow).
- Zainfekowane pliki na Linuxie to czesto wirusy dla Windowsa w Pobranych lub w poczcie – dla
  Linuxa nieszkodliwe, ale warto je usunac.
