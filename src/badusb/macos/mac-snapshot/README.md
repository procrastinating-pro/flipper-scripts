# mac-snapshot – migawka macOS

Skrypt BadUSB, ktory otwiera Terminal (Spotlight), wpisuje skompresowany
skrypt `mac_snapshot.sh` do `~/mac_snapshot.sh`, sprawdza jego sume SHA-256, uruchamia go
systemowym `/bin/bash` i usuwa po zakonczeniu. Haslo sudo wpisujesz sam, gdy terminal o nie poprosi.

Gotowy plik dla Flippera: [`badusb/macos/migawka-mac.txt`](../../../../badusb/macos/migawka-mac.txt)

## Co robi

Odpowiednik punktu przywracania z Windowsa – warto uruchomic przed aktualizacja albo instalacja
programow, ktorym nie ufasz.

| Krok | Co |
|---|---|
| Sprawdzenie | dysk systemowy APFS, wolne miejsce |
| Migawka | `tmutil localsnapshot` – natychmiastowa lokalna migawka APFS; skrypt sprawdza, ze powstala (`tmutil listlocalsnapshots /`) |
| Time Machine | dysk kopii i ostatnia kopia; pelna kopia teraz (`tmutil startbackup --block`) – **tylko po potwierdzeniu** |
| Przywracanie | instrukcja dla trybu odzyskiwania i dla pojedynczych plikow |

## Budowanie

```bash
./build.sh
```

Wspolny generator dla macOS: [`../sh-payload.sh`](../sh-payload.sh).

## Wymagania i ograniczenia

- macOS 11 lub nowszy; uklad klawiatury **ABC / U.S. / Polski Pro**.
- Przy pierwszym dostepie do folderow (Pulpit, Dokumenty) macOS moze zapytac, czy Terminal
  moze z nich korzystac – zezwol.
- Lokalne migawki macOS usuwa sam po ok. 24 godzinach albo gdy brakuje miejsca – to
  zabezpieczenie na krotko, nie kopia zapasowa.
- Na niektorych wersjach macOS lokalne migawki dzialaja tylko z wlaczonym Time Machine.
