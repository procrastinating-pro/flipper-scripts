# mac-reports – raporty macOS do pliku

Skrypt BadUSB, ktory otwiera Terminal (Spotlight), wpisuje skompresowany
skrypt `mac_reports.sh` do `~/mac_reports.sh`, sprawdza jego sume SHA-256, uruchamia go
systemowym `/bin/bash` i usuwa po zakonczeniu. Haslo sudo jest opcjonalne – bez niego jeden raport jest pomijany.

Gotowy plik dla Flippera: [`badusb/macos/raporty-mac.txt`](../../../../badusb/macos/raporty-mac.txt)

## Co robi

Raporty trafiaja do folderu `Raport-<komputer>-<data>` na pulpicie i do ZIP-a obok; na koncu
Finder pokazuje gotowy ZIP. Skrypt niczego nie zmienia i niczego nie wysyla. Trwa zwykle 2–5 minut.

| Plik | Zawartosc |
|---|---|
| `00-spis.txt` | spis plikow i wynik kazdego kroku, ostrzezenie o danych osobowych |
| `01-system.txt` | `sw_vers`, `uptime`, `system_profiler -detailLevel mini` (sprzet, pamiec, ekrany, audio, USB, Thunderbolt, Bluetooth, kamera – bez numerow seryjnych) |
| `02-dyski.txt` | `diskutil list`, `diskutil apfs list`, `df`, informacje o dyskach i SMART; `smartctl -a`, jesli jest zainstalowany |
| `03-zasilanie.txt` | bateria i jej kondycja, ustawienia `pmset`, blokady uspienia, historia uspienia i wybudzen |
| `04-programy.txt` | aplikacje (`SPApplicationsDataType`), pakiety Homebrew |
| `05-autostart.txt` | LaunchAgents / LaunchDaemons, rozszerzenia systemowe i jadra spoza Apple |
| `05-autostart-tlo.txt` | elementy logowania i w tle (`sfltool dumpbtm`) – **wymaga sudo** |
| `06-procesy.txt` | 30 procesow zajmujacych najwiecej pamieci, 15 najbardziej obciazajacych procesor, pamiec, uslugi spoza Apple |
| `07-siec.txt` | uslugi i karty sieciowe, `ifconfig`, trasy, DNS, proxy, `/etc/hosts`, Wi-Fi |
| `08-aktualizacje.txt` | `softwareupdate --history`, historia instalacji |
| `09-zabezpieczenia.txt` | SIP, Gatekeeper, FileVault, zapora, wersja XProtect, MDM |
| `10-dziennik.txt` | bledy krytyczne (fault) z 24 h, bledy z ostatniej godziny, przyczyny wylaczen z 7 dni |
| `11-awarie.txt` + `awarie/` | lista raportow awarii programow i jadra (panic) z 14 dni, kopie 30 najnowszych |

## Prywatnosc

Raport zawiera nazwe komputera i uzytkownika, adresy IP i MAC, nazwy sieci Wi-Fi, liste
aplikacji i dzienniki. Wysylaj go tylko osobie, ktorej ufasz.

## Budowanie

```bash
./build.sh
```

Wspolny generator dla macOS: [`../sh-payload.sh`](../sh-payload.sh).

## Wymagania i ograniczenia

- macOS 11 lub nowszy; uklad klawiatury **ABC / U.S. / Polski Pro**.
- Przy pierwszym dostepie do folderow (Pulpit, Dokumenty) macOS moze zapytac, czy Terminal
  moze z nich korzystac – zezwol.
