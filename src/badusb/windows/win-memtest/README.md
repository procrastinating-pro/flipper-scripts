# win-memtest – test pamieci RAM

Skrypt BadUSB, ktory otwiera PowerShell (Win+R), wpisuje skompresowany skrypt
`win_memtest.ps1` do `%TEMP%`, sprawdza jego sume SHA-256 i uruchamia go.
Prosi o uprawnienia administratora (okno UAC – potwierdzasz sam). Na koncu skrypt usuwa swoj plik.

Gotowy plik dla Flippera: [`badusb/windows/test-ramu-windows.txt`](../../../../badusb/windows/test-ramu-windows.txt)

## Co robi

| Krok | Co |
|---|---|
| Moduly RAM | gniazdo, rozmiar, typ (DDR4/DDR5...), predkosc, producent, model; ile pamieci widzi system |
| Poprzednie wyniki | zdarzenia `MemoryDiagnostics-Results` z dziennika System: 1201 – brak bledow, 1202 – bledy pamieci (z podpowiedzia, co dalej) |
| Zaplanowanie testu | `bcdedit /bootsequence {memdiag}` (to samo robi `mdsched`) – **tylko po potwierdzeniu** |
| Restart | pytanie o restart teraz |

Po tescie Windows uruchamia sie normalnie i pokazuje powiadomienie z wynikiem.
Uruchom skrypt jeszcze raz, zeby zobaczyc wynik w sekcji "Poprzednie wyniki".

## Budowanie

```bash
./build.sh
```

Wspolny generator dla Windows: [`../ps-payload.sh`](../ps-payload.sh).

## Wymagania i ograniczenia

- Windows 10 lub 11 z Windows PowerShell 5.1 (jest w systemie).
- Uklad klawiatury: **Polski (programisty)** albo **US**.
- Test standardowy trwa 15–30 minut (dluzej przy duzej ilosci RAM). W trakcie: **F1** – zmiana
  trybu (Rozszerzony jest dokladniejszy, trwa kilka godzin), **Esc** – przerwanie.
- Test Windowsa nie wykrywa wszystkich usterek. Przy podejrzeniu RAM mimo dobrego wyniku uzyj
  MemTest86 z pendrive'a.
