# mac-repair – naprawa macOS

Skrypt BadUSB, ktory otwiera Terminal (Spotlight), wpisuje skompresowany
skrypt `mac_repair.sh` do `~/mac_repair.sh`, sprawdza jego sume SHA-256, uruchamia go
systemowym `/bin/bash` i usuwa po zakonczeniu. Haslo sudo wpisujesz sam, gdy terminal o nie poprosi.

Gotowy plik dla Flippera: [`badusb/macos/naprawa-mac.txt`](../../../../badusb/macos/naprawa-mac.txt)

## Co robi

| Krok | Co |
|---|---|
| Dysk | `diskutil verifyVolume` na woluminie systemowym i woluminie danych (sprawdzenie na zywo), `diskutil verifyDisk` (mapa partycji), stan SMART |
| Zabezpieczenia | SIP (`csrutil status`), Gatekeeper (`spctl --status`), podpisany wolumin systemowy |
| 1/5 Uprawnienia | `diskutil resetUserPermissions / <uid>` – naprawa uprawnien w katalogu domowym |
| 2/5 "Otworz za pomoca" | odbudowa bazy Launch Services (`lsregister -kill -r`) – duplikaty i zle ikony aplikacji |
| 3/5 Spotlight | `mdutil -E /` – ponowne indeksowanie, gdy wyszukiwanie nie znajduje plikow |
| 4/5 Cache | czcionki (`atsutil databases -remove`) i DNS |
| 5/5 Konserwacja | `periodic daily weekly monthly` |

Kroki 1–5 wykonuja sie **tylko po potwierdzeniu** (`t`). Gdy dysk wymaga naprawy, skrypt podaje
instrukcje dla trybu odzyskiwania (Pierwsza pomoc w Narzedziu dyskowym) – osobno dla Apple
Silicon i Intela.

## Budowanie

```bash
./build.sh
```

Wspolny generator dla macOS: [`../sh-payload.sh`](../sh-payload.sh).

## Wymagania i ograniczenia

- macOS 11 lub nowszy; uklad klawiatury **ABC / U.S. / Polski Pro**.
- Przy pierwszym dostepie do folderow (Pulpit, Dokumenty) macOS moze zapytac, czy Terminal
  moze z nich korzystac – zezwol.
- Dysku z dzialajacym systemem nie da sie naprawic – tylko sprawdzic. Naprawa: tryb odzyskiwania.
- `resetUserPermissions` moze wymagac "Pelnego dostepu do dysku" dla Terminala.
