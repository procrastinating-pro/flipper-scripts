# mac-updreset – reset aktualizacji macOS

Skrypt BadUSB, ktory otwiera Terminal (Spotlight), wpisuje skompresowany
skrypt `mac_updreset.sh` do `~/mac_updreset.sh`, sprawdza jego sume SHA-256, uruchamia go
systemowym `/bin/bash` i usuwa po zakonczeniu. Haslo sudo wpisujesz sam, gdy terminal o nie poprosi.

Gotowy plik dla Flippera: [`badusb/macos/reset-aktualizacji-mac.txt`](../../../../badusb/macos/reset-aktualizacji-mac.txt)

## Co robi

Odpowiednik resetu Windows Update – gdy aktualizacje sie nie pobieraja, wisza albo koncza bledem.
Niczego nie instaluje.

| Krok | Co |
|---|---|
| Diagnoza | wolne miejsce (aktualizacje potrzebuja 15–30 GB), roznica zegara (`sntp`), dostepnosc serwerow aktualizacji Apple, wlasny katalog i program beta, zarzadzanie MDM |
| Katalog | przywrocenie oficjalnego katalogu Apple (`softwareupdate --clear-catalog`) – **po potwierdzeniu**, tylko gdy ustawiony jest inny |
| Uslugi | restart `softwareupdated` i `mobileassetd`, zamkniecie Ustawien systemowych |
| Wyszukanie | `softwareupdate -l` |

## Budowanie

```bash
./build.sh
```

Wspolny generator dla macOS: [`../sh-payload.sh`](../sh-payload.sh).

## Wymagania i ograniczenia

- macOS 11 lub nowszy; uklad klawiatury **ABC / U.S. / Polski Pro**.
