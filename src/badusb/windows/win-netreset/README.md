# win-netreset – reset sieci Windows

Skrypt BadUSB, ktory otwiera PowerShell (Win+R), wpisuje skompresowany skrypt
`win_netreset.ps1` do `%TEMP%`, sprawdza jego sume SHA-256 i uruchamia go.
Skrypt prosi o uprawnienia administratora (okno UAC – potwierdzasz sam),
naprawia siec w nowym oknie i na koncu usuwa swoj plik.

Gotowy plik dla Flippera: [`badusb/windows/reset-sieci-windows.txt`](../../../../badusb/windows/reset-sieci-windows.txt)

## Co robi

Dziala etapami – kazdy kolejny tylko wtedy, gdy poprzedni nie pomogl:

| Etap | Co | Kiedy |
|---|---|---|
| Test | karta z brama domyslna, adres APIPA (169.254.x.x), ping do bramy i do 1.1.1.1 / 8.8.8.8, DNS, internet (HTTP – ten sam test co Windows, `msftconnecttest.com`); informuje o wlaczonym proxy i wpisach w pliku `hosts` | zawsze |
| Wylaczone karty | `Enable-NetAdapter` | tylko po potwierdzeniu (`t`) |
| Lekki reset | `Clear-DnsClientCache`, czyszczenie cache ARP, `ipconfig /release` + `/renew` na kartach z DHCP, `Restart-NetAdapter` na kartach fizycznych, ponowny test | gdy test nie przeszedl (gdy przeszedl – tylko po potwierdzeniu) |
| Pelny reset | zapis konfiguracji (`ipconfig /all` itd.) do pliku na pulpicie, `netsh winsock reset`, `netsh int ip reset`, `netsh int ipv6 reset` | gdy siec dalej nie dziala i **potwierdzisz** (`t`) |

Po pelnym resecie potrzebny jest restart – skrypt o niego pyta.

Za "dzialajaca siec" skrypt uznaje dzialajacy DNS i HTTP. Brak odpowiedzi
na ping (brama, 1.1.1.1) jest tylko ostrzezeniem – wiele sieci blokuje ping.

## Budowanie

```bash
./build.sh
```

Wspolny generator dla Windows: [`../ps-payload.sh`](../ps-payload.sh).

## Wymagania i ograniczenia

- Windows 10 lub 11 z Windows PowerShell 5.1 (jest w systemie).
- Uklad klawiatury: **Polski (programisty)** albo **US**.
- Lekki reset na chwile rozlacza siec (takze Wi-Fi) – przerwie pobieranie,
  rozmowy wideo i polaczenia VPN.
- Pelny reset kasuje recznie ustawione adresy IP i DNS – skrypt ostrzega o
  kartach ze statycznym adresem i zapisuje konfiguracje do
  `siec-przed-resetem-*.txt` na pulpicie. Niektore VPN, antywirusy i zapory
  trzeba po nim zainstalowac ponownie.
- Nie zmienia ustawien proxy, pliku `hosts` ani zapory – tylko o nich informuje.
- Nie robi "Resetowania sieci" z Ustawien (usuwa i instaluje karty od nowa) –
  skrypt podpowiada je na koncu, gdy nic nie pomoglo.
- Jesli test pokazuje "inna odpowiedz", siec zwykle wymaga zalogowania w
  przegladarce (hotel, lotnisko) – reset tu nie pomoze.
