# mac-avscan – skan antywirusowy macOS (ClamAV)

Skrypt BadUSB, ktory otwiera Terminal (Spotlight), wpisuje skompresowany
skrypt `mac_avscan.sh` do `~/mac_avscan.sh`, sprawdza jego sume SHA-256, uruchamia go
systemowym `/bin/bash` i usuwa po zakonczeniu. Haslo podajesz tylko przy instalacji Homebrew albo przenoszeniu plikow innych uzytkownikow.

Gotowy plik dla Flippera: [`badusb/macos/skan-av-mac.txt`](../../../../badusb/macos/skan-av-mac.txt)

## Co robi

| Krok | Co |
|---|---|
| Wbudowana ochrona | wersja i data aktualizacji XProtect, Gatekeeper, SIP |
| Autostart | elementy LaunchAgents / LaunchDaemons spoza Apple z programem i podpisem (`codesign`) – najczestsze miejsce zlosliwego oprogramowania na Macu |
| Instalacja | brak ClamAV – **instalacja po potwierdzeniu** przez Homebrew (`brew install clamav`); brak Homebrew – najpierw **instalacja Homebrew po potwierdzeniu** (oficjalny instalator z brew.sh) |
| Sygnatury | konfiguracja `freshclam.conf` z pliku przykladowego (przy pierwszym uruchomieniu), `freshclam` |
| Wybor skanu | `1` szybki (Pobrane, Pulpit, Dokumenty, autostart, katalogi tymczasowe, `/Users/Shared`; domyslny – Enter), `2` katalog domowy, `3` katalog domowy i Aplikacje, `0` bez skanu |
| Skan | `clamscan -r -i`; pliki powyzej 100 MB, cache i kosz sa pomijane |
| Kwarantanna | przeniesienie wykrytych plikow do `~/Kwarantanna-<data>` (bez prawa wykonywania, z lista oryginalnych sciezek) – **tylko po potwierdzeniu** |

### Instalowane po potwierdzeniu

- Homebrew (jesli go nie ma),
- `clamav` z Homebrew (z sygnaturami ok. 300 MB).

## Budowanie

```bash
./build.sh
```

Wspolny generator dla macOS: [`../sh-payload.sh`](../sh-payload.sh).

## Wymagania i ograniczenia

- macOS 11 lub nowszy; uklad klawiatury **ABC / U.S. / Polski Pro**.
- Przy pierwszym dostepie do folderow (Pulpit, Dokumenty) macOS moze zapytac, czy Terminal
  moze z nich korzystac – zezwol.
- macOS moze pytac o dostep Terminala do folderow – bez zgody te foldery zostana pominiete.
- Skan katalogu domowego trwa zwykle od kilkunastu minut do ponad godziny.
