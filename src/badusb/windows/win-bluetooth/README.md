# win-bluetooth – reset Bluetooth

Skrypt BadUSB, ktory otwiera PowerShell (Win+R), wpisuje skompresowany skrypt
`win_bluetooth.ps1` do `%TEMP%`, sprawdza jego sume SHA-256 i uruchamia go.
Prosi o uprawnienia administratora (okno UAC – potwierdzasz sam). Na koncu skrypt usuwa swoj plik.

Gotowy plik dla Flippera: [`badusb/windows/reset-bluetooth-windows.txt`](../../../../badusb/windows/reset-bluetooth-windows.txt)

## Co robi

| Krok | Co |
|---|---|
| Adapter | adapter Bluetooth i jego stan; brak adaptera – podpowiedz (BIOS, tryb samolotowy, sterownik) |
| Uslugi | `bthserv`, `BTAGService`, `BthAvctpSvc`, `BluetoothUserService` – przywrocenie wylaczonych, restart |
| Adapter – ponowne wlaczenie | wylaczenie i wlaczenie adaptera – **po potwierdzeniu** |
| Urzadzenia | lista sparowanych (adres, nazwa, stan); usuniecie wybranego (`BluetoothRemoveDevice`, do ponownego sparowania) – **po potwierdzeniu** |

## Budowanie

```bash
./build.sh
```

Wspolny generator dla Windows: [`../ps-payload.sh`](../ps-payload.sh).

## Wymagania i ograniczenia

- Windows 10 lub 11 z Windows PowerShell 5.1 (jest w systemie).
- Uklad klawiatury: **Polski (programisty)** albo **US**.
