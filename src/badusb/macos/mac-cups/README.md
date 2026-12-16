# mac-cups – reset kolejki drukarki

Skrypt BadUSB, ktory otwiera Terminal (Spotlight), wpisuje skompresowany
skrypt `mac_cups.sh` do `~/mac_cups.sh`, sprawdza jego sume SHA-256, uruchamia go
systemowym `/bin/bash` i usuwa po zakonczeniu. Haslo sudo wpisujesz sam, gdy terminal o nie poprosi.

Gotowy plik dla Flippera: [`badusb/macos/reset-drukarki-mac.txt`](../../../../badusb/macos/reset-drukarki-mac.txt)

## Co robi

| Krok | Co |
|---|---|
| Drukarki przed resetem | nazwa, stan, liczba zadan, drukarka domyslna |
| Kolejka | `cancel -a`, zatrzymanie CUPS, usuniecie plikow z `/private/var/spool/cups` |
| Restart | `launchctl kickstart -k system/org.cups.cupsd` |
| Wstrzymane drukarki | `cupsenable`, `cupsaccept` |
| Strona testowa | na drukarce domyslnej – **tylko po potwierdzeniu** |
| Pelny reset | usuniecie **wszystkich** drukarek (jak "Resetuj system drukowania") – **tylko po potwierdzeniu** |

## Budowanie

```bash
./build.sh
```

Wspolny generator dla macOS: [`../sh-payload.sh`](../sh-payload.sh).

## Wymagania i ograniczenia

- macOS 11 lub nowszy; uklad klawiatury **ABC / U.S. / Polski Pro**.
- Usuwa **wszystkie** zadania w kolejce, tez te, ktore jeszcze czekaja na wydruk.
