# mac-netreset – reset sieci macOS

Skrypt BadUSB, ktory otwiera Terminal (Spotlight), wpisuje skompresowany
skrypt `mac_netreset.sh` do `~/mac_netreset.sh`, sprawdza jego sume SHA-256, uruchamia go
systemowym `/bin/bash` i usuwa po zakonczeniu. Haslo sudo wpisujesz sam, gdy terminal o nie poprosi.

Gotowy plik dla Flippera: [`badusb/macos/reset-sieci-mac.txt`](../../../../badusb/macos/reset-sieci-mac.txt)

## Co robi

Dziala etapami – kazdy kolejny tylko wtedy, gdy poprzedni nie pomogl:

| Etap | Co |
|---|---|
| Test | brama i adres (w tym 169.254.x.x – brak DHCP), ping do bramy i 1.1.1.1 / 8.8.8.8, DNS, internet (HTTP, `captive.apple.com` – wykrywa tez strone logowania w hotelu); informacja o serwerach DNS, proxy i wpisach w `/etc/hosts` |
| Lekki reset | cache DNS (`dscacheutil -flushcache`, `mDNSResponder`), odnowienie DHCP na aktywnych kartach (`ipconfig set enX DHCP`), wylaczenie i wlaczenie Wi-Fi, ponowny test (gdy siec dzialala – tylko po potwierdzeniu) |
| Pelny reset | usuniecie konfiguracji sieci z `/Library/Preferences/SystemConfiguration` (kopia na pulpicie: `siec-przed-resetem-<data>`) i restart – **tylko po potwierdzeniu** |

## Budowanie

```bash
./build.sh
```

Wspolny generator dla macOS: [`../sh-payload.sh`](../sh-payload.sh).

## Wymagania i ograniczenia

- macOS 11 lub nowszy; uklad klawiatury **ABC / U.S. / Polski Pro**.
- Przy pierwszym dostepie do folderow (Pulpit, Dokumenty) macOS moze zapytac, czy Terminal
  moze z nich korzystac – zezwol.
- Pelny reset kasuje lokalizacje sieci, recznie ustawione adresy IP i DNS oraz recznie dodane
  profile VPN. Do sieci Wi-Fi trzeba sie polaczyc ponownie (hasla zostaja w peku kluczy).
