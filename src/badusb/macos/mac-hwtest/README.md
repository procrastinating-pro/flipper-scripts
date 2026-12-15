# mac-hwtest – test podzespolow Maca

Skrypt BadUSB, ktory otwiera Terminal, wpisuje skompresowany skrypt `mac_hwtest.sh`,
sprawdza jego sume SHA-256 i uruchamia go. Najpierw wykrywa sprzet, potem testuje
to, co znalazl.

Gotowy plik dla Flippera: [`badusb/macos/diagnostyka-mac.txt`](../../../../badusb/macos/diagnostyka-mac.txt)

## Co testuje

| Podzespol | Test |
|---|---|
| CPU | obciazenie wszystkich watkow z weryfikacja kazdego wyniku obliczen, wykrywanie throttlingu |
| RAM | test 12 wzorcow zapisu/odczytu, presja pamieci, SWAP, status modulow (Intel) |
| Dyski | SMART, zapis+odczyt z pominieciem cache i weryfikacja kazdego bloku, predkosc; `smartctl` jesli zainstalowany |
| Bateria | kondycja, cykle, temperatura, blad permanentny, balans napiec ogniw, zasilacz |
| Siec | Wi-Fi (sygnal, SNR), router, Internet, DNS, HTTPS, Ethernet |
| Inne | GPU/Metal, ekrany, audio, kamera, klawiatura/gladzik, Bluetooth, USB/Thunderbolt, kernel panic |

Tryb interaktywny (`-i`, domyslny w pliku dla Flippera): test glosnika, martwych
pikseli, kamery i wszystkich klawiszy liter/cyfr.

## Opcje `mac_hwtest.sh`

```
-q, --quick        szybki test (~30 s)
-f, --full         pelny test (~5 min): 2 min stresu CPU, weryfikacja woluminu, logi wylaczen
-i, --interactive  testy z udzialem uzytkownika
    --json         wynik w JSON
    --no-color     bez kolorow
    --no-report    bez zapisu raportu do ~/mac_hwtest_*.txt
```

Kod wyjscia: 0 = OK, 1 = uwagi, 2 = bledy krytyczne. Nie wymaga sudo, dziala
z `/bin/bash` 3.2 dostarczanym z macOS (11+).

## Budowanie

```bash
./build.sh            # z opcja -i (domyslnie)
./build.sh -i -f      # pelny test interaktywny
```

## Wymagania i ograniczenia

- Uklad klawiatury na Macu: **ABC / U.S. / Polski Pro** (zwykly „Polski” przestawia znaki).
- Przy pierwszym podlaczeniu Flippera macOS moze pokazac „Asystenta klawiatury” – zamknij go.
- Nie testuje wentylatorow, czujnikow ani mikrofonu (wymagaja sudo / zgody TCC).
  Do tego sluzy Apple Diagnostics: Apple Silicon – przytrzymaj zasilanie przy starcie,
  potem Cmd+D; Intel – przytrzymaj D przy starcie.
