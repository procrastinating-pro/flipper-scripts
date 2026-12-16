# mac-appstore – naprawa App Store

Skrypt BadUSB, ktory otwiera Terminal (Spotlight), wpisuje skompresowany
skrypt `mac_appstore.sh` do `~/mac_appstore.sh`, sprawdza jego sume SHA-256, uruchamia go
systemowym `/bin/bash` i usuwa po zakonczeniu. Nie wymaga hasla sudo.

Gotowy plik dla Flippera: [`badusb/macos/naprawa-app-store-mac.txt`](../../../../badusb/macos/naprawa-app-store-mac.txt)

## Co robi

Odpowiednik naprawy Sklepu Microsoft – gdy App Store sie nie otwiera, pobieranie wisi albo
aplikacje sie nie aktualizuja.

| Krok | Co |
|---|---|
| Diagnoza | wolne miejsce, dostepnosc `apps.apple.com` |
| Procesy | zamkniecie App Store i procesow pobierania (`appstoreagent`, `storedownloadd`, `storeaccountd`, `commerce`...) |
| Cache | usuniecie cache App Store z `~/Library/Caches` i katalogu cache uzytkownika |
| Aktualizacje | `mas outdated` – lista aktualizacji z App Store |
| Ponowne otwarcie | `open -a "App Store"` |

### Instalowane po potwierdzeniu

- `mas` przez Homebrew (a gdy nie ma Homebrew – najpierw Homebrew).

## Budowanie

```bash
./build.sh
```

Wspolny generator dla macOS: [`../sh-payload.sh`](../sh-payload.sh).

## Wymagania i ograniczenia

- macOS 11 lub nowszy; uklad klawiatury **ABC / U.S. / Polski Pro**.
