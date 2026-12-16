# win-storefix – naprawa Sklepu Microsoft i aplikacji

Skrypt BadUSB, ktory otwiera PowerShell (Win+R), wpisuje skompresowany skrypt
`win_storefix.ps1` do `%TEMP%`, sprawdza jego sume SHA-256 i uruchamia go.
Dziala bez uprawnien administratora – aplikacje rejestruje sie dla biezacego konta. Na koncu skrypt usuwa swoj plik.

Gotowy plik dla Flippera: [`badusb/windows/naprawa-sklepu-windows.txt`](../../../../badusb/windows/naprawa-sklepu-windows.txt)

## Co robi

| Krok | Co |
|---|---|
| Diagnoza | roznica zegara z `time.windows.com` (zly czas psuje logowanie do Sklepu), wylaczone uslugi (`InstallService`, `wuauserv`, `BITS`, `ClipSVC`, `AppXSvc`), blokada Sklepu zasadami grupy |
| Brakujacy Sklep | `wsreset -i` – **instalacja po potwierdzeniu** (`t`) |
| Brakujacy winget | `Add-AppxPackage -RegisterByFamilyName Microsoft.DesktopAppInstaller` – **instalacja po potwierdzeniu** |
| Cache Sklepu | `wsreset` (Sklep otworzy sie sam – mozna go zamknac) |
| Ponowna rejestracja | Sklep i jego skladniki (`StorePurchaseApp`, `DesktopAppInstaller`, `VCLibs`, `UI.Xaml`, `WindowsAppRuntime`, `NET.Native`) z ich manifestow |
| Wszystkie aplikacje | ponowna rejestracja wszystkich aplikacji konta – **tylko po potwierdzeniu**, kilka minut |

## Budowanie

```bash
./build.sh
```

Wspolny generator dla Windows: [`../ps-payload.sh`](../ps-payload.sh).

## Wymagania i ograniczenia

- Windows 10 lub 11 z Windows PowerShell 5.1 (jest w systemie).
- Uklad klawiatury: **Polski (programisty)** albo **US**.
- Wylaczonych uslug Windows Update skrypt nie wlacza – podpowiada `reset-wu-windows.txt`.
- Aplikacje otwarte w trakcie sa pomijane – zamknij je przed uruchomieniem.
