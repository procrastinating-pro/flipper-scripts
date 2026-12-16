# win-audio – reset dzwieku

Skrypt BadUSB, ktory otwiera PowerShell (Win+R), wpisuje skompresowany skrypt
`win_audio.ps1` do `%TEMP%`, sprawdza jego sume SHA-256 i uruchamia go.
Prosi o uprawnienia administratora (okno UAC – potwierdzasz sam). Na koncu skrypt usuwa swoj plik.

Gotowy plik dla Flippera: [`badusb/windows/reset-dzwieku-windows.txt`](../../../../badusb/windows/reset-dzwieku-windows.txt)

## Co robi

| Krok | Co |
|---|---|
| Karty dzwiekowe | urzadzenia klasy MEDIA i ich stan |
| Urzadzenia audio | glosniki, sluchawki, mikrofony (`AudioEndpoint`) i ich stan; glosnosc i wyciszenie domyslnego wyjscia (Core Audio) |
| Wyciszenie / glosnosc | wlaczenie dzwieku i ustawienie 50% przy bardzo niskiej glosnosci – **po potwierdzeniu** |
| Uslugi | wylaczone `Audiosrv` / `AudioEndpointBuilder` – przywrocenie; restart obu |
| Urzadzenia z bledem | wylaczenie i wlaczenie (jak odlaczenie i podlaczenie) – **po potwierdzeniu** |
| Dzwiek testowy | dzwiek systemowy – **po potwierdzeniu** |

## Budowanie

```bash
./build.sh
```

Wspolny generator dla Windows: [`../ps-payload.sh`](../ps-payload.sh).

## Wymagania i ograniczenia

- Windows 10 lub 11 z Windows PowerShell 5.1 (jest w systemie).
- Uklad klawiatury: **Polski (programisty)** albo **US**.
