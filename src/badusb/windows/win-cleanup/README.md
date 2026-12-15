# win-cleanup – sprzatanie systemu Windows

Skrypt BadUSB, ktory otwiera PowerShell (Win+R), wpisuje skompresowany skrypt
`win_cleanup.ps1` do `%TEMP%`, sprawdza jego sume SHA-256 i uruchamia go.
Skrypt prosi o uprawnienia administratora (okno UAC – potwierdzasz sam),
sprzata w nowym oknie i na koncu usuwa swoj plik.

Gotowy plik dla Flippera: [`badusb/windows/sprzatanie-windows.txt`](../../../../badusb/windows/sprzatanie-windows.txt)

## Co czysci

Usuwa tylko dane, ktore system i programy odtworza same. Pliki aktualnie
uzywane sa pomijane. Kosz oproznia dopiero po Twoim potwierdzeniu (`t`).

| Co | Jak | Administrator |
|---|---|---|
| Pliki tymczasowe uzytkownika | `%TEMP%`, pliki starsze niz 1 dzien | nie |
| Zrzuty awarii programow | `%LOCALAPPDATA%\CrashDumps`, starsze niz 30 dni | nie |
| Pliki tymczasowe systemu | `C:\Windows\Temp`, starsze niz 1 dzien | tak |
| Pobrane pliki Windows Update | `SoftwareDistribution\Download` (na czas czyszczenia zatrzymuje uslugi Windows Update i BITS); pomijane, gdy trwa instalacja aktualizacji albo czeka restart | tak |
| Optymalizacja dostarczania | `Delete-DeliveryOptimizationCache` | tak |
| Zrzuty pamieci i raporty bledow | `C:\Windows\Minidump`, `MEMORY.DMP`, raporty WER – starsze niz 30 dni | tak |
| Magazyn skladnikow | `DISM /Online /Cleanup-Image /StartComponentCleanup` (stare wersje skladnikow po aktualizacjach); pomijane, gdy czeka restart | tak |
| Kosz | `Clear-RecycleBin` – **tylko po potwierdzeniu**, z liczba elementow i rozmiarem | nie |

Jesli istnieje `Windows.old` (poprzednia wersja systemu), skrypt tylko o nim
informuje – usuniecie odbiera mozliwosc powrotu, wiec robisz to sam w
Ustawienia > System > Pamiec > Pliki tymczasowe.

Na koncu skrypt wypisuje, ile miejsca zwolnil na dysku systemowym, oraz liczbe
bledow. Bez zgody w oknie UAC czysci tylko pozycje bez administratora.

## Budowanie

```bash
./build.sh
```

Wspolny generator dla Windows: [`../ps-payload.sh`](../ps-payload.sh).

## Wymagania i ograniczenia

- Windows 10 lub 11 z Windows PowerShell 5.1 (jest w systemie).
- Uklad klawiatury: **Polski (programisty)** albo **US**.
- Krok DISM moze trwac kilkanascie minut – nie wylaczaj komputera, dopoki
  skrypt nie skonczy. Miejsce zwolnione przez DISM moze pojawic sie dopiero
  po restarcie.
- Nie czysci cache przegladarek ani folderu Pobrane – to wymaga Twojej decyzji.
- Stare zrzuty awarii sa usuwane po 30 dniach – jesli diagnozujesz niebieskie
  ekrany, uruchom diagnostyke ([`win-hwtest`](../win-hwtest/README.md)) przed
  sprzataniem.
