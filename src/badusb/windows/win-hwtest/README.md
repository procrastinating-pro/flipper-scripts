# win-hwtest – diagnostyka systemu Windows i podzespolow

Skrypt BadUSB, ktory otwiera PowerShell (Win+R), wpisuje skompresowany skrypt
`win_hwtest.ps1` do `%TEMP%`, sprawdza jego sume SHA-256 i uruchamia go.
Najpierw wykrywa sprzet, potem testuje to, co znalazl.

Gotowy plik dla Flippera: [`badusb/windows/diagnostyka-windows.txt`](../../../../badusb/windows/diagnostyka-windows.txt)

## Co sprawdza

| Obszar | Test |
|---|---|
| System | wymagany restart, ostatnia udana aktualizacja i nieudane instalacje (historia Windows Update), aktywacja; w trybie `-Full` oczekujace aktualizacje |
| Zabezpieczenia | Defender: ochrona w czasie rzeczywistym, wiek sygnatur, wykryte zagrozenia (albo inny antywirus z Centrum zabezpieczen), wylaczona zapora |
| CPU | obciazenie wszystkich watkow z weryfikacja kazdego wyniku obliczen (SHA-256), spadek wydajnosci w drugiej polowie testu, czestotliwosc pod obciazeniem wzgledem nominalnej, strefa termiczna ACPI (administrator) |
| RAM | zajetosc, pamiec zadeklarowana (commit), moduly (pojemnosc, predkosc, producent), test 9 wzorcow zapisu/odczytu |
| Dyski | stan dyskow (Storage), liczniki SMART (administrator): zuzycie SSD, temperatura, nienaprawione bledy, godziny pracy; przewidywana awaria; wolne miejsce i stan woluminow; zapis z pominieciem bufora (WriteThrough) i odczyt z weryfikacja kazdego bloku |
| Bateria | kondycja i cykle (`powercfg /batteryreport`), naladowanie, zasilacz |
| GPU/ekran | karty graficzne, sterownik (wykrywa „Podstawowa karta grafiki”), rozdzielczosc i odswiezanie, liczba ekranow, resety sterownika (TDR) |
| Audio | usluga Windows Audio, karty dzwiekowe, wejscia/wyjscia, zablokowany mikrofon w ustawieniach prywatnosci |
| Inne | kamera (i blokada w ustawieniach prywatnosci), klawiatura, mysz/gladzik, Bluetooth, Wi-Fi (SSID, sygnal), Ethernet (predkosc lacza), router/DNS/HTTPS/Internet |
| Urzadzenia | urzadzenia z bledem albo bez sterownika (Menedzer urzadzen), kontrolery USB |
| Dziennik zdarzen | z ostatnich 14 dni: bledy sprzetowe WHEA, niebieskie ekrany (BSOD), nieoczekiwane wylaczenia, bledy dysku i NTFS, ograniczanie CPU przez firmware |
| Stabilnosc | awarie programow (najczestsze), indeks niezawodnosci, obraz systemu (DISM CheckHealth, administrator), zrzuty awarii |

Tryb interaktywny (`-Interactive`, domyslny w pliku dla Flippera): pytanie
o uprawnienia administratora, test glosnikow (lewy/prawy kanal), martwych
pikseli (pelny ekran w kolorach), kamery (aplikacja Aparat) i wszystkich
klawiszy liter/cyfr.

## Opcje `win_hwtest.ps1`

```
-Quick        szybki test (~30 s)
-Full         pelny test (~5 min): 2 min stresu CPU, wieksze testy, oczekujace aktualizacje
-Interactive  testy z udzialem uzytkownika, pytanie o administratora
-Admin        uruchom jako administrator bez pytania (okno UAC)
-Json         wynik w JSON
-NoColor      bez kolorow
-NoReport     bez zapisu raportu do %USERPROFILE%\win_hwtest_*.txt
-Help         pomoc
```

Kod wyjscia: 0 = OK, 1 = uwagi, 2 = bledy krytyczne.

Bez uprawnien administratora skrypt dziala, ale pomija liczniki SMART,
temperatury i sprawdzenie obrazu systemu. Po zgodzie w oknie UAC diagnostyka
startuje od nowa w nowym oknie PowerShell jako administrator.

## Budowanie

```bash
./build.sh                          # z opcja -Interactive (domyslnie)
./build.sh -Interactive -Full       # pelny test interaktywny
./build.sh -Interactive -Admin      # od razu prosi o administratora
```

Wspolny generator dla Windows: [`../ps-payload.sh`](../ps-payload.sh).
Plik dla Flippera wylacza PSReadLine, wpisuje dane base64 jako kolejne linie
`$b+='...'`, rozpakowuje je do `%TEMP%\win_hwtest.ps1`, sprawdza sume i
dopiero wtedy uruchamia skrypt. `build.sh` przerywa budowanie, jesli skrypt
zawiera znaki spoza ASCII (PowerShell 5.1 czyta pliki bez BOM jako ANSI).

## Wymagania i ograniczenia

- Windows 10 lub 11 z Windows PowerShell 5.1 (jest w systemie).
- Uklad klawiatury: **Polski (programisty)** (domyslny w polskim Windows)
  albo **US**. Uklad „Polski (214)” przestawia znaki.
- Wpisywanie przez Flippera trwa kilka minut (ok. 24 tys. znakow) – nie dotykaj
  klawiatury i nie przelaczaj okien w tym czasie.
- Antywirus inny niz Defender moze zablokowac skrypt PowerShell uruchomiony
  z `-ExecutionPolicy Bypass` – wtedy pojawi sie jego komunikat.
- Nie zastapi testow offline: pelny test RAM to `mdsched.exe` (Diagnostyka
  pamieci systemu Windows), test producenta dysku albo `chkdsk C: /r`.
- Temperatury z WMI (strefy ACPI) sa na wielu komputerach niedostepne albo
  przyblizone; do dokladnych temperatur CPU potrzebne sa zewnetrzne programy.
- W maszynie wirtualnej SMART, temperatury i bateria sa niedostepne.
