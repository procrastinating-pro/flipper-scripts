# win-wureset – reset Windows Update

Skrypt BadUSB, ktory otwiera PowerShell (Win+R), wpisuje skompresowany skrypt
`win_wureset.ps1` do `%TEMP%`, sprawdza jego sume SHA-256 i uruchamia go.
Skrypt prosi o uprawnienia administratora (okno UAC – potwierdzasz sam),
resetuje Windows Update w nowym oknie i na koncu usuwa swoj plik.

Gotowy plik dla Flippera: [`badusb/windows/reset-wu-windows.txt`](../../../../badusb/windows/reset-wu-windows.txt)

Uzyj go, gdy aktualizacje sie zawieszaja, nie pobieraja albo koncza bledem
(np. `0x80070002`, `0x8024xxxx`). Skrypt niczego nie instaluje – po resecie
zainstaluj aktualizacje w Ustawieniach albo skryptem
[`aktualizacja-windows.txt`](../win-update/README.md).

## Co robi

| Etap | Co |
|---|---|
| Diagnoza | do 5 nieudanych aktualizacji z ostatnich 60 dni (data, kod bledu, nazwa); stan uslug `wuauserv`, `bits`, `cryptsvc`, `msiserver`, `UsoSvc`; informacja o zasadach WSUS / blokadzie Windows Update i o proxy WinHTTP |
| Wylaczone uslugi | usluga z typem `Disabled` dostaje z powrotem domyslny typ uruchamiania (czesty efekt programow "odchudzajacych" Windows) |
| Zatrzymanie uslug | wszystkie piec, z ponawianiem (niektore wstaja same) |
| `SoftwareDistribution` | zmiana nazwy na `SoftwareDistribution.old` – pobrane aktualizacje i baza Windows Update tworza sie od nowa |
| `catroot2` | zmiana nazwy na `catroot2.old` – baza podpisow tworzy sie od nowa |
| Kolejka BITS | usuniecie plikow z `%ProgramData%\Microsoft\Network\Downloader` |
| Uruchomienie uslug | `cryptsvc`, `bits`, `wuauserv`, `UsoSvc` |
| Test | wyszukiwanie aktualizacji przez API Windows Update (lista dostepnych) i `UsoClient StartScan`, zeby Ustawienia tez je pokazaly |

Poprzednie foldery `*.old` (z wczesniejszego resetu) sa usuwane przed zmiana nazwy.

Ostrzezenia przed resetem:

- system czeka na restart po aktualizacjach – skrypt proponuje najpierw restart;
- trwa instalacja (`TiWorker` / `TrustedInstaller`) – skrypt konczy prace,
  chyba ze potwierdzisz (`t`), ze instalacja sie zawiesila.

## Budowanie

```bash
./build.sh
```

Wspolny generator dla Windows: [`../ps-payload.sh`](../ps-payload.sh).

## Wymagania i ograniczenia

- Windows 10 lub 11 z Windows PowerShell 5.1 (jest w systemie).
- Uklad klawiatury: **Polski (programisty)** albo **US**.
- Po resecie historia aktualizacji w Ustawieniach jest pusta (zostaje w
  `SoftwareDistribution.old`), a Windows pobiera aktualizacje od nowa.
- Kolejka BITS jest wspolna – inne programy (np. aktualizatory przegladarek)
  pobiora swoje pliki ponownie.
- Nie zmienia zasad grupy (WSUS w firmie) ani proxy – tylko o nich informuje.
- Gdy bledy zostana po restarcie, przyczyna moze byc w plikach systemowych
  ([`win-repair`](../win-repair/README.md): DISM + SFC) albo w sieci
  ([`win-netreset`](../win-netreset/README.md)).
