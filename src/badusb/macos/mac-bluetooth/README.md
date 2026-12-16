# mac-bluetooth – reset Bluetooth

Skrypt BadUSB, ktory otwiera Terminal (Spotlight), wpisuje skompresowany
skrypt `mac_bluetooth.sh` do `~/mac_bluetooth.sh`, sprawdza jego sume SHA-256, uruchamia go
systemowym `/bin/bash` i usuwa po zakonczeniu. Haslo sudo wpisujesz sam, gdy terminal o nie poprosi.

Gotowy plik dla Flippera: [`badusb/macos/reset-bluetooth-mac.txt`](../../../../badusb/macos/reset-bluetooth-mac.txt)

## Co robi

| Krok | Co |
|---|---|
| Stan | wlaczony/wylaczony, chipset, polaczone i niepolaczone urzadzenia |
| Restart | `bluetoothd` (macOS uruchamia go sam) |
| Wylaczenie i wlaczenie | `blueutil --power 0/1` |
| Urzadzenia | lista sparowanych; usuniecie wybranego (do ponownego sparowania) – **po potwierdzeniu** |
| Pelny reset | usuniecie konfiguracji Bluetooth (**wszystkie** parowania) i restart – **tylko po potwierdzeniu** |

### Instalowane po potwierdzeniu

- `blueutil` przez Homebrew (a gdy nie ma Homebrew – najpierw Homebrew); bez niego skrypt robi tylko
  restart uslugi i pelny reset.

## Budowanie

```bash
./build.sh
```

Wspolny generator dla macOS: [`../sh-payload.sh`](../sh-payload.sh).

## Wymagania i ograniczenia

- macOS 11 lub nowszy; uklad klawiatury **ABC / U.S. / Polski Pro**.
- Po pelnym resecie klawiature i mysz Bluetooth trzeba sparowac od nowa – miej pod reka kabel albo inna klawiature.
