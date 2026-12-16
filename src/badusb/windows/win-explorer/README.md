# win-explorer – restart Eksploratora i bufora ikon

Skrypt BadUSB, ktory otwiera PowerShell (Win+R), wpisuje skompresowany skrypt
`win_explorer.ps1` do `%TEMP%`, sprawdza jego sume SHA-256 i uruchamia go.
Nie wymaga uprawnien administratora. Na koncu skrypt usuwa swoj plik.

Gotowy plik dla Flippera: [`badusb/windows/restart-eksploratora-windows.txt`](../../../../badusb/windows/restart-eksploratora-windows.txt)

## Co robi

Pomaga, gdy pasek zadan lub menu Start sie zawiesza, ikony sa puste, zle albo nieaktualne,
a miniatury zdjec sie nie pokazuja.

| Krok | Co |
|---|---|
| Zamkniecie Eksploratora | `Stop-Process explorer` – otwarte okna Eksploratora plikow sie zamkna, pasek zadan zniknie na kilka sekund |
| Bufor ikon i miniatur | usuniecie `iconcache_*.db`, `thumbcache_*.db` (`%LOCALAPPDATA%\Microsoft\Windows\Explorer`) i starego `IconCache.db`; kilka prob, bo Windows potrafi sam wznowic Eksplorator |
| Skojarzenia ikon | `ie4uinit -show` |
| Uruchomienie Eksploratora | `explorer.exe`, z kontrola, ze wstal |
| Menu Start, wyszukiwanie | restart `StartMenuExperienceHost`, `SearchHost`, `ShellExperienceHost` (Windows uruchamia je sam ponownie) |

## Budowanie

```bash
./build.sh
```

Wspolny generator dla Windows: [`../ps-payload.sh`](../ps-payload.sh).

## Wymagania i ograniczenia

- Windows 10 lub 11 z Windows PowerShell 5.1 (jest w systemie).
- Uklad klawiatury: **Polski (programisty)** albo **US**.
- Ikony i miniatury moga przez chwile ladowac sie wolniej – Windows buduje bufor od nowa.
- Pliki zablokowane przez inne programy zostaja; odbuduja sie po restarcie komputera.
