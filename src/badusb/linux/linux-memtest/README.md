# linux-memtest – test pamieci RAM

Skrypt BadUSB, ktory otwiera terminal (Ctrl+Alt+T), wpisuje skompresowany
skrypt `linux_memtest.sh` do `~/linux_memtest.sh`, sprawdza jego sume SHA-256, uruchamia go i
usuwa po zakonczeniu. Haslo sudo wpisujesz sam, gdy terminal o nie poprosi.

Gotowy plik dla Flippera: [`badusb/linux/test-ramu-linux.txt`](../../../../badusb/linux/test-ramu-linux.txt)

## Co robi

| Krok | Co |
|---|---|
| Pamiec | `free`, moduly z `dmidecode` (gniazdo, rozmiar, typ, predkosc, producent) |
| Bledy zgloszone przez system | liczniki EDAC (pamiec ECC: korygowane i niekorygowane), bledy sprzetowe (MCE) w dzienniku jadra |
| 1 – test w systemie | `memtester` na czesci wolnej pamieci (domyslnie 60%, najwyzej 4 GB – mozna podac wlasna ilosc), 1 przebieg |
| 2 – pelny test przy starcie | memtest86+ z menu GRUB, zaplanowany jednorazowo (`grub-reboot`), restart po potwierdzeniu |

### Instalowane po potwierdzeniu

- `memtester` (test 1),
- `memtest86+` (test 2; na Archu z UEFI `memtest86+-efi`), potem aktualizacja menu GRUB.

## Budowanie

```bash
./build.sh
```

Wspolny generator dla Linuxa: [`../sh-payload.sh`](../sh-payload.sh).

## Wymagania i ograniczenia

- Skrot **Ctrl+Alt+T** musi otwierac terminal (w niektorych srodowiskach trzeba go ustawic).
- Uklad klawiatury: **US** albo **Polski (programisty)**.
- Test w dzialajacym systemie nie obejmuje calej pamieci – do pewnej diagnozy sluzy test 2.
- Z wlaczonym Secure Boot memtest86+ moze sie nie uruchomic (skrypt ostrzega).
- Bez GRUB (np. systemd-boot) test 2 trzeba uruchomic z pendrive'a (memtest.org).
