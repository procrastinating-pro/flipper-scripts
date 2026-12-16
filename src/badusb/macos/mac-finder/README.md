# mac-finder – restart Findera i Docka

Skrypt BadUSB, ktory otwiera Terminal (Spotlight), wpisuje skompresowany
skrypt `mac_finder.sh` do `~/mac_finder.sh`, sprawdza jego sume SHA-256, uruchamia go
systemowym `/bin/bash` i usuwa po zakonczeniu. Haslo jest potrzebne tylko do odbudowy cache ikon.

Gotowy plik dla Flippera: [`badusb/macos/restart-findera-mac.txt`](../../../../badusb/macos/restart-findera-mac.txt)

## Co robi

Odpowiednik restartu Eksploratora Windows – gdy Finder, Dock lub pasek menu sie zawiesza albo
ikony sa zle. Okna programow zostaja otwarte.

| Krok | Co |
|---|---|
| Cache ikon | usuniecie `com.apple.iconservices.store` i cache ikon Docka – **po potwierdzeniu** (wymaga hasla, pelna odbudowa po restarcie Maca) |
| Launchpad | przywrocenie domyslnego ukladu – **po potwierdzeniu** |
| Quick Look | `qlmanage -r`, `qlmanage -r cache` |
| Restart | `Finder`, `Dock`, `SystemUIServer` (pasek menu), `ControlCenter`, `NotificationCenter` – macOS uruchamia je sam |

## Budowanie

```bash
./build.sh
```

Wspolny generator dla macOS: [`../sh-payload.sh`](../sh-payload.sh).

## Wymagania i ograniczenia

- macOS 11 lub nowszy; uklad klawiatury **ABC / U.S. / Polski Pro**.
