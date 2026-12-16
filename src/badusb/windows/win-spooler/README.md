# win-spooler – reset kolejki drukarki

Skrypt BadUSB, ktory otwiera PowerShell (Win+R), wpisuje skompresowany skrypt
`win_spooler.ps1` do `%TEMP%`, sprawdza jego sume SHA-256 i uruchamia go.
Prosi o uprawnienia administratora (okno UAC – potwierdzasz sam). Na koncu skrypt usuwa swoj plik.

Gotowy plik dla Flippera: [`badusb/windows/reset-drukarki-windows.txt`](../../../../badusb/windows/reset-drukarki-windows.txt)

## Co robi

Pomaga, gdy wydruk "wisi" w kolejce, nie da sie go anulowac albo drukarka przestala drukowac.

| Krok | Co |
|---|---|
| Wylaczona usluga | gdy Bufor wydruku (`Spooler`) jest wylaczony, wlacza go **tylko po potwierdzeniu** (bywa wylaczany celowo po luce PrintNightmare) |
| Drukarki przed resetem | nazwa, stan (gotowa, offline, brak papieru...), liczba zadan, drukarka domyslna |
| Zatrzymanie | `Stop-Service Spooler` i procesy sterownikow (`PrintIsolationHost`, `splwow64`) |
| Kolejka | usuniecie plikow z `C:\Windows\System32\spool\PRINTERS` |
| Uruchomienie | `Start-Service Spooler`, stan drukarek po resecie |
| Strona testowa | `Win32_Printer.PrintTestPage` na drukarce domyslnej – **tylko po potwierdzeniu** |

## Budowanie

```bash
./build.sh
```

Wspolny generator dla Windows: [`../ps-payload.sh`](../ps-payload.sh).

## Wymagania i ograniczenia

- Windows 10 lub 11 z Windows PowerShell 5.1 (jest w systemie).
- Uklad klawiatury: **Polski (programisty)** albo **US**.
- Usuwa **wszystkie** zadania w kolejce, tez te, ktore jeszcze czekaja na wydruk.
