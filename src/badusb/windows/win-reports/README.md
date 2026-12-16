# win-reports – raporty Windows do pliku

Skrypt BadUSB, ktory otwiera PowerShell (Win+R), wpisuje skompresowany skrypt
`win_reports.ps1` do `%TEMP%`, sprawdza jego sume SHA-256 i uruchamia go.
Skrypt prosi o uprawnienia administratora (okno UAC – potwierdzasz sam),
zbiera raporty w nowym oknie i na koncu usuwa swoj plik.

Gotowy plik dla Flippera: [`badusb/windows/raporty-windows.txt`](../../../../badusb/windows/raporty-windows.txt)

Przydaje sie, gdy ktos ma pomoc z komputerem zdalnie: zbierasz raport jednym
skryptem i wysylasz jeden plik ZIP. Skrypt niczego nie zmienia w systemie i
niczego nie wysyla.

## Co zbiera

Wszystko trafia do folderu `Raport-<komputer>-<data>` na pulpicie i do
`Raport-<komputer>-<data>.zip` obok. Na koncu Eksplorator pokazuje gotowy ZIP.

| Plik | Zawartosc | Administrator |
|---|---|---|
| `00-spis.txt` | spis plikow, wynik kazdego kroku, ostrzezenie o danych osobowych | nie |
| `01-system.txt` | `systeminfo`, wersja i build, czas pracy od uruchomienia | nie |
| `02-msinfo32.txt` | pelny raport `msinfo32 /report` (do 5 minut) | nie |
| `03-dxdiag.txt` | `dxdiag /t` – grafika, dzwiek, DirectX | nie |
| `04-dyski.txt` | dyski fizyczne, woluminy; SMART i stan BitLockera (bez kluczy odzyskiwania) | czesciowo |
| `05-sterowniki.csv` | `driverquery /v` | nie |
| `05-urzadzenia-z-problemami.txt` | urzadzenia z bledem w Menedzerze urzadzen | nie |
| `06-programy.csv` | zainstalowane programy (nazwa, wersja, wydawca, data) | nie |
| `07-autostart.txt` | programy przy starcie, zadania harmonogramu spoza Microsoft | nie |
| `08-procesy-uslugi.txt` | 30 procesow zajmujacych najwiecej pamieci, uslugi automatyczne, ktore nie dzialaja | nie |
| `09-siec.txt` | `ipconfig /all`, karty, routing, proxy, Wi-Fi, wpisy w `hosts` | nie |
| `09-wifi.html` | `netsh wlan show wlanreport` – historia polaczen Wi-Fi | tak |
| `10-aktualizacje.txt` | 60 ostatnich pozycji historii Windows Update z kodami bledow, `Get-HotFix` | nie |
| `11-zabezpieczenia.txt` | antywirusy, stan Defendera i jego wykrycia, zapora | nie |
| `12-bledy-system.txt`, `12-bledy-aplikacje.txt` | bledy i zdarzenia krytyczne z 7 dni: najczestsze i pelna lista | nie |
| `dzienniki\System.evtx`, `Application.evtx` | dzienniki zdarzen z 7 dni (do otwarcia w Podgladzie zdarzen) | tak |
| `13-bateria.html` | `powercfg /batteryreport` – tylko laptopy | nie |
| `13-energia.html` | `powercfg /energy` – 30-sekundowy pomiar problemow z zasilaniem | tak |
| `minidump\` | 5 ostatnich zrzutow awarii (niebieskie ekrany) | tak |

Bez zgody w oknie UAC skrypt zbiera tylko pozycje bez administratora, a w
`00-spis.txt` zaznacza, ktore pominal. Krok, ktory sie nie uda, nie przerywa
pozostalych.

## Prywatnosc

Raport zawiera dane o komputerze i uzytkowniku: nazwe komputera i
uzytkownika, adresy IP i MAC, nazwy sieci Wi-Fi, liste programow, dzienniki
zdarzen i zrzuty pamieci. Wysylaj go tylko osobie, ktorej ufasz. Hasel ani
kluczy BitLockera skrypt nie zbiera.

## Budowanie

```bash
./build.sh
```

Wspolny generator dla Windows: [`../ps-payload.sh`](../ps-payload.sh).

## Wymagania i ograniczenia

- Windows 10 lub 11 z Windows PowerShell 5.1 (jest w systemie).
- Uklad klawiatury: **Polski (programisty)** albo **US**.
- Calosc trwa zwykle 3–6 minut (najdluzej `msinfo32` i pomiar energii).
- ZIP ma zwykle kilka do kilkudziesieciu MB, najwiecej zajmuja dzienniki
  `.evtx` i zrzuty awarii.
- Folder trafia na pulpit konta, na ktorym dziala okno administratora. Jesli
  w oknie UAC podasz haslo innego konta, raport bedzie na jego pulpicie.
