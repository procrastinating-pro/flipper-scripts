# linux-bluetooth – reset Bluetooth

Skrypt BadUSB, ktory otwiera terminal (Ctrl+Alt+T), wpisuje skompresowany
skrypt `linux_bluetooth.sh` do `~/linux_bluetooth.sh`, sprawdza jego sume SHA-256, uruchamia go i
usuwa po zakonczeniu. Haslo sudo wpisujesz sam, gdy terminal o nie poprosi.

Gotowy plik dla Flippera: [`badusb/linux/reset-bluetooth-linux.txt`](../../../../badusb/linux/reset-bluetooth-linux.txt)

## Co robi

| Krok | Co |
|---|---|
| BlueZ | brak – **instalacja po potwierdzeniu**; usluga nie dziala – uruchomienie i wlaczenie przy starcie (**po potwierdzeniu**) |
| Blokada | `rfkill` – odblokowanie **po potwierdzeniu**; informacja o blokadzie sprzetowej |
| Adapter | stan (`bluetoothctl show`), wlaczenie; brak adaptera – bledy z dziennika jadra |
| Restart | `systemctl restart bluetooth`, wlaczenie adaptera |
| Sterownik | ponowne zaladowanie `btusb` – automatycznie, gdy adaptera nie widac, inaczej **po potwierdzeniu** |
| Urzadzenia | lista sparowanych ze stanem polaczenia; usuniecie wybranego (do ponownego sparowania) – **po potwierdzeniu** |

### Instalowane po potwierdzeniu

- `bluez` (na Archu tez `bluez-utils`).

## Budowanie

```bash
./build.sh
```

Wspolny generator dla Linuxa: [`../sh-payload.sh`](../sh-payload.sh).

## Wymagania i ograniczenia

- Skrot **Ctrl+Alt+T** musi otwierac terminal (w niektorych srodowiskach trzeba go ustawic).
- Uklad klawiatury: **US** albo **Polski (programisty)**.
