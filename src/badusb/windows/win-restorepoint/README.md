# win-restorepoint – punkt przywracania systemu Windows

Skrypt BadUSB, ktory otwiera PowerShell (Win+R), wpisuje skompresowany skrypt
`win_restorepoint.ps1` do `%TEMP%`, sprawdza jego sume SHA-256 i uruchamia go.
Skrypt prosi o uprawnienia administratora (okno UAC – potwierdzasz sam),
tworzy punkt w nowym oknie i na koncu usuwa swoj plik.

Gotowy plik dla Flippera: [`badusb/windows/punkt-przywracania-windows.txt`](../../../../badusb/windows/punkt-przywracania-windows.txt)

Warto go uruchomic przed sprzataniem, naprawa, resetami albo instalacja
sterownikow i programow, ktorym nie ufasz.

## Co robi

| Etap | Co |
|---|---|
| Zasady grupy | gdy przywracanie systemu jest wylaczone zasadami (`DisableSR` / `DisableConfig`), konczy prace z informacja |
| Ochrona systemu | stan na dysku systemowym i zajete miejsce na punkty; gdy jest wylaczona – `Enable-ComputerRestore` i miejsce do 5% dysku, **tylko po potwierdzeniu** (`t`) |
| Wolne miejsce | ostrzezenie, gdy na dysku jest mniej niz 1 GB |
| Opis | pytanie o opis punktu (Enter = `Punkt reczny <data i godzina>`) |
| Punkt | `Checkpoint-Computer -RestorePointType MODIFY_SETTINGS` |
| Sprawdzenie | porownanie listy punktow przed i po – skrypt nie ufa samemu poleceniu, bo Windows potrafi po cichu pominac punkt |
| Lista | 5 ostatnich punktow i podpowiedz, jak przywrocic system |

Windows tworzy domyslnie najwyzej jeden punkt na 24 godziny. Skrypt na czas
tworzenia punktu ustawia `SystemRestorePointCreationFrequency = 0`
(`HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore`), a potem
przywraca poprzednia wartosc (albo usuwa wpis, jesli go nie bylo).

## Jak przywrocic system

- Windows dziala: **Win+R > `rstrui`** i wybierz punkt.
- Windows nie startuje: **Rozwiazywanie problemow > Opcje zaawansowane >
  Przywracanie systemu** (ekran odzyskiwania pojawia sie po 2–3 nieudanych
  startach).

Przywrocenie cofa programy, sterowniki, aktualizacje i rejestr do stanu z
chwili utworzenia punktu. Pliki uzytkownika (dokumenty, zdjecia) zostaja.

## Budowanie

```bash
./build.sh
```

Wspolny generator dla Windows: [`../ps-payload.sh`](../ps-payload.sh).

## Wymagania i ograniczenia

- Windows 10 lub 11 z Windows PowerShell 5.1 (jest w systemie).
- Uklad klawiatury: **Polski (programisty)** albo **US**.
- Punkt przywracania to nie kopia zapasowa: nie chroni plikow uzytkownika i
  ginie razem z dyskiem. Stare punkty Windows usuwa sam, gdy brakuje miejsca.
- Obejmuje tylko dysk systemowy.
