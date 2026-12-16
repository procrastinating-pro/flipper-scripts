# mac-audio – reset dzwieku

Skrypt BadUSB, ktory otwiera Terminal (Spotlight), wpisuje skompresowany
skrypt `mac_audio.sh` do `~/mac_audio.sh`, sprawdza jego sume SHA-256, uruchamia go
systemowym `/bin/bash` i usuwa po zakonczeniu. Haslo sudo wpisujesz sam, gdy terminal o nie poprosi.

Gotowy plik dla Flippera: [`badusb/macos/reset-dzwieku-mac.txt`](../../../../badusb/macos/reset-dzwieku-mac.txt)

## Co robi

| Krok | Co |
|---|---|
| Stan | urzadzenia audio, domyslne wyjscie i wejscie, glosnosc, wyciszenie |
| Wyciszenie / glosnosc | wlaczenie dzwieku i ustawienie 50% przy bardzo niskiej glosnosci – **po potwierdzeniu** |
| Restart | `coreaudiod` (Core Audio) |
| Ustawienia fabryczne | usuniecie zapamietanych ustawien audio (`/Library/Preferences/Audio`, Ustawienia Audio MIDI) – **po potwierdzeniu** |
| Dzwiek testowy | `afplay` – **po potwierdzeniu** |

## Budowanie

```bash
./build.sh
```

Wspolny generator dla macOS: [`../sh-payload.sh`](../sh-payload.sh).

## Wymagania i ograniczenia

- macOS 11 lub nowszy; uklad klawiatury **ABC / U.S. / Polski Pro**.
