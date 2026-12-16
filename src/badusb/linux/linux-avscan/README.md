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
| Skan | kazdy rodzaj: wielowatkowo przez demona ClamAV (`clamdscan --multiscan --fdpass`, tyle watkow, ile `MaxThreads` demona i rdzeni) – demon dziala tylko w trakcie skanu; bez demona lub przy malej ilosci wolnej pamieci (< 2 GB) – `clamscan -r -i` jako root na jednym rdzeniu (pliki powyzej 100 MB pomijane) |
| Wynik | lista wykrytych plikow i nazw zagrozen; przerwany skan (Ctrl+C) pokazuje wyniki z przeskanowanej czesci; podsumowanie na koncu |
| Obrazy kontenerow | trafienia w `/var/lib/containerd`, `/var/lib/docker`, `/var/lib/containers` i `~/.local/share/containers` sa pokazane osobno i **nigdy nie sa przenoszone** (uszkodziloby to obraz); zwykle to falszywe alarmy – reguly YARA lub sygnatury w obrazach narzedzi bezpieczenstwa |
| Kwarantanna | wybrane numery plikow (albo `w` – wszystkie) trafiaja do `~/Kwarantanna-<data>` (bez prawa wykonywania, z lista oryginalnych sciezek); Enter – zadne |
| rkhunter | test rootkitow i podejrzanych zmian w plikach systemowych – **po potwierdzeniu**; brak rkhuntera – instalacja po potwierdzeniu; przy pierwszym uruchomieniu zapisuje stan plikow (`--propupd`) |

### Instalowane po potwierdzeniu

- `clamav` (+ `clamav-update` na Fedorze) – ok. 300 MB z sygnaturami,
- demon ClamAV (`clamav-daemon` na Debianie/Ubuntu, `clamd` na Fedorze) – do skanu wielowatkowego; po instalacji autostart jest wylaczany (demon zajmuje ok. 1 GB RAM),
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
- Skan calego systemu na jednym rdzeniu (bez demona) zwykle trwa ponad godzine; wielowatkowo – kilka razy krocej.
- Na Fedorze i Archu skrypt wlacza w konfiguracji demona gniazdo `LocalSocket` (i zakomentowuje linie `Example`), jesli sa wylaczone.
- Ostrzezenia rkhuntera to czesto falszywe alarmy (np. po aktualizacji pakietow).
- Zainfekowane pliki na Linuxie to czesto wirusy dla Windowsa w Pobranych lub w poczcie – dla
  Linuxa nieszkodliwe, ale warto je usunac.
