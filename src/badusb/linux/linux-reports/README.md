# linux-reports – raporty Linux do pliku

Skrypt BadUSB, ktory otwiera terminal (Ctrl+Alt+T), wpisuje skompresowany
skrypt `linux_reports.sh` do `~/linux_reports.sh`, sprawdza jego sume SHA-256, uruchamia go i
usuwa po zakonczeniu. Haslo sudo jest opcjonalne – bez niego czesc raportow jest pomijana.

Gotowy plik dla Flippera: [`badusb/linux/raporty-linux.txt`](../../../../badusb/linux/raporty-linux.txt)

## Co robi

Raporty trafiaja do folderu `Raport-<komputer>-<data>` na pulpicie (albo w katalogu domowym)
i do archiwum `.tar.gz` obok. Skrypt niczego nie zmienia i niczego nie wysyla. Trwa zwykle 1–3 minuty.

| Plik | Zawartosc | sudo |
|---|---|---|
| `00-spis.txt` | spis plikow i wynik kazdego kroku, ostrzezenie o danych osobowych | nie |
| `01-system.txt` | `os-release`, `uname`, `uptime`, `hostnamectl`, sesja graficzna, parametry jadra | nie |
| `02-sprzet.txt` | `inxi -Fxxz` (bez danych osobowych), `lscpu`, `free`, `lspci -nnk`, `lsusb`, `sensors`; plyta i BIOS z `dmidecode` (bez numerow seryjnych) | czesciowo |
| `03-dyski.txt` | `lsblk`, `df`, `findmnt`; `smartctl -a` dla kazdego dysku (bez numerow seryjnych); `btrfs device stats` | czesciowo |
| `04-pakiety.txt` | zainstalowane pakiety, Flatpak, Snap | nie |
| `05-aktualizacje.txt` | historia apt / dnf / pacman / zypper, wymagany restart | nie |
| `06-uslugi-procesy.txt` | nieudane uslugi, czas startu (`systemd-analyze blame`), 30 procesow zajmujacych najwiecej pamieci, autostart | nie |
| `07-siec.txt` | `ip`, trasy, DNS, `/etc/hosts`, NetworkManager, `rfkill`, nasluchujace porty | nie |
| `08-bledy-dziennik.txt` | `journalctl -p err` z biezacego i poprzedniego uruchomienia, lista uruchomien | nie |
| `09-jadro.txt` | `dmesg` – bledy i ostrzezenia, bledy sprzetowe (MCE, AER, I/O) | tak |
| `10-awarie.txt` | awarie programow (`coredumpctl`, `/var/crash`) | nie |

### Instalowane po potwierdzeniu

Jedno pytanie o wszystkie brakujace: `inxi` (podsumowanie sprzetu), `smartmontools` (stan
dyskow), `lm-sensors` (temperatury).

## Prywatnosc

Raport zawiera nazwe komputera i uzytkownika, adresy IP i MAC, liste programow i dzienniki
systemowe. Wysylaj go tylko osobie, ktorej ufasz.

## Budowanie

```bash
./build.sh
```

Wspolny generator dla Linuxa: [`../sh-payload.sh`](../sh-payload.sh).

## Wymagania i ograniczenia

- Skrot **Ctrl+Alt+T** musi otwierac terminal (w niektorych srodowiskach trzeba go ustawic).
- Uklad klawiatury: **US** albo **Polski (programisty)**.
- Obslugiwane menedzery pakietow: apt, dnf, pacman, zypper, apk; systemy rpm-ostree czesciowo.
