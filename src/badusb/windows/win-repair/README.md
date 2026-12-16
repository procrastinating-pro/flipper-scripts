# win-repair – naprawa systemu Windows (DISM + SFC)

Skrypt BadUSB, ktory otwiera PowerShell (Win+R), wpisuje skompresowany skrypt
`win_repair.ps1` do `%TEMP%`, sprawdza jego sume SHA-256 i uruchamia go.
Skrypt prosi o uprawnienia administratora (okno UAC – potwierdzasz sam),
naprawia system w nowym oknie i na koncu usuwa swoj plik.

Gotowy plik dla Flippera: [`badusb/windows/naprawa-windows.txt`](../../../../badusb/windows/naprawa-windows.txt)

## Co robi

| Krok | Jak | Kiedy |
|---|---|---|
| Skan obrazu systemu | `Repair-WindowsImage -Online -ScanHealth` (= `DISM /Online /Cleanup-Image /ScanHealth`) | zawsze |
| Naprawa obrazu systemu | `Repair-WindowsImage -Online -RestoreHealth` (= `DISM ... /RestoreHealth`), pliki pobierane z Windows Update | tylko gdy skan znalazl uszkodzenia |
| Pliki systemowe | `sfc /scannow`; wynik (pliki naprawione i nienaprawione) odczytany z `C:\Windows\Logs\CBS\CBS.log` | zawsze, po DISM – SFC bierze pliki z naprawionego obrazu |
| Dysk systemowy | `Repair-Volume -Scan` (= `chkdsk C: /scan`, bez restartu) | tylko NTFS |
| Naprawa dysku | `fsutil dirty set C:` – chkdsk przy nastepnym uruchomieniu | tylko gdy skan znalazl bledy i **potwierdzisz** (`t`) |

Na koncu wypisuje podsumowanie (`OK` / `NAPR` – naprawiono / `UWAGA` / `BLAD`)
i, jesli trzeba, pyta o restart.

Dodatkowo:

- Jesli system czeka na restart po aktualizacjach, na poczatku proponuje
  restart (DISM i SFC moga wtedy odmowic naprawy). Po restarcie uruchom skrypt
  jeszcze raz.
- Ostrzega, gdy laptop dziala na baterii.
- Nie pozwala komputerowi zasnac w trakcie.
- Gdy SFC cos znalazl, zapisuje linie `[SR]` z CBS.log do `sfcdetails.txt` na
  pulpicie.

## Budowanie

```bash
./build.sh
```

Wspolny generator dla Windows: [`../ps-payload.sh`](../ps-payload.sh).

## Wymagania i ograniczenia

- Windows 10 lub 11 z Windows PowerShell 5.1 (jest w systemie).
- Uklad klawiatury: **Polski (programisty)** albo **US**.
- Calosc trwa zwykle 15–45 minut. Nie wylaczaj komputera, dopoki skrypt nie
  skonczy.
- Naprawa obrazu potrzebuje internetu (pliki z Windows Update). Bez niego albo
  przy blokadzie WSUS w firmie potrzebny jest obraz ISO i
  `DISM /Online /Cleanup-Image /RestoreHealth /Source:...` – skrypt tego nie robi.
- Jesli obraz jest w stanie `NonRepairable` albo SFC wciaz nie moze naprawic
  plikow po restarcie i ponownym uruchomieniu, zostaje naprawa przez instalacje
  w miejscu (`setup.exe` z obrazu ISO, z zachowaniem plikow i aplikacji).
- Zeby tylko sprawdzic stan systemu bez naprawy, uzyj diagnostyki
  ([`win-hwtest`](../win-hwtest/README.md)).
