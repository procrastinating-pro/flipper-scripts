# win-avscan – skan antywirusowy (Microsoft Defender)

Skrypt BadUSB, ktory otwiera PowerShell (Win+R), wpisuje skompresowany skrypt
`win_avscan.ps1` do `%TEMP%`, sprawdza jego sume SHA-256 i uruchamia go.
Skrypt prosi o uprawnienia administratora (okno UAC – potwierdzasz sam),
skanuje w nowym oknie i na koncu usuwa swoj plik.

Gotowy plik dla Flippera: [`badusb/windows/skan-av-windows.txt`](../../../../badusb/windows/skan-av-windows.txt)

## Co robi

| Etap | Co |
|---|---|
| Stan ochrony | tryb pracy Defendera (normalny / pasywny przy innym antywirusie), ochrona w czasie rzeczywistym, ochrona przed naruszeniem, wiek sygnatur, kiedy byl ostatni skan szybki i pelny, do 5 wykryc z ostatnich 30 dni |
| Sygnatury | `Update-MpSignature` (zapasowo `MpCmdRun -SignatureUpdate`); bez internetu skan uzyje starych sygnatur |
| Wybor skanu | `1` szybki (domyslny, Enter), `2` pelny, `3` offline, `0` bez skanu |
| Skan | `Start-MpScan -ScanType QuickScan` / `FullScan` z licznikiem czasu; komputer nie zasnie w trakcie |
| Skan offline | `Start-MpWDOScan` – **restart** i skan przed startem Windows (ok. 15 min); tylko po potwierdzeniu (`t`) |
| Wynik | wykryte zagrozenia: nazwa, waga, stan (kwarantanna, usuniete...), plik |
| Usuwanie | gdy zostaly aktywne zagrozenia – `Remove-MpThreat` tylko po potwierdzeniu (`t`) |

Na koncu skrypt pokazuje, czy Defender zaleca skan pelny albo potrzebuje
restartu, i w razie potrzeby proponuje restart.

Defender sam stosuje domyslne akcje (zwykle kwarantanna) do zagrozen
znalezionych w trakcie skanu – skrypt pyta tylko o te, ktore zostaly aktywne.

## Budowanie

```bash
./build.sh
```

Wspolny generator dla Windows: [`../ps-payload.sh`](../ps-payload.sh).

## Wymagania i ograniczenia

- Windows 10 lub 11 z Windows PowerShell 5.1 (jest w systemie).
- Uklad klawiatury: **Polski (programisty)** albo **US**.
- Dziala tylko z Microsoft Defender. Gdy Defender jest wylaczony, skrypt
  podaje nazwe zainstalowanego antywirusa i konczy prace. W trybie pasywnym
  skan dziala, ale zagrozenia usuwa glowny antywirus.
- Skan pelny trwa zwykle od 30 minut do kilku godzin i spowalnia komputer.
- Nie zmienia ustawien Defendera (wykluczen, ochrony w czasie rzeczywistym) –
  tylko o nich informuje.
- Wynik skanu offline zobaczysz po restarcie w Zabezpieczenia Windows >
  Ochrona przed wirusami i zagrozeniami > Historia ochrony.
