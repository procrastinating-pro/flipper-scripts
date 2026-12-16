# linux-netreset – reset sieci Linux

Skrypt BadUSB, ktory otwiera terminal (Ctrl+Alt+T), wpisuje skompresowany
skrypt `linux_netreset.sh` do `~/linux_netreset.sh`, sprawdza jego sume SHA-256, uruchamia go i
usuwa po zakonczeniu. Haslo sudo wpisujesz sam, gdy terminal o nie poprosi.

Gotowy plik dla Flippera: [`badusb/linux/reset-sieci-linux.txt`](../../../../badusb/linux/reset-sieci-linux.txt)

## Co robi

Dziala etapami – kazdy kolejny tylko wtedy, gdy poprzedni nie pomogl:

| Etap | Co |
|---|---|
| Test | trasa domyslna i brama, ping do bramy i 1.1.1.1 / 8.8.8.8, DNS (`getent`), internet (HTTP, `detectportal.firefox.com` – wykrywa tez strone logowania w hotelu); informacja o serwerach DNS, proxy i wpisach w `/etc/hosts` |
| Lekki reset | odblokowanie Wi-Fi/Bluetooth (`rfkill`, po potwierdzeniu), cache DNS (`resolvectl flush-caches`, nscd, dnsmasq), cache ARP, restart NetworkManagera / systemd-networkd / ifupdown, ponowny test (gdy siec dzialala – tylko po potwierdzeniu) |
| Pelny reset | odlaczenie fizycznych kart sieciowych od sterownika i ponowne podlaczenie (`unbind`/`bind` – jak wyjecie i wlozenie karty), ponowny test – **tylko po potwierdzeniu** |

Zapisana konfiguracja sieci (polaczenia, hasla Wi-Fi) nie jest zmieniana.

### Instalowane po potwierdzeniu

- `curl` – gdy nie ma ani curl, ani wget (test polaczenia z internetem).

## Budowanie

```bash
./build.sh
```

Wspolny generator dla Linuxa: [`../sh-payload.sh`](../sh-payload.sh).

## Wymagania i ograniczenia

- Skrot **Ctrl+Alt+T** musi otwierac terminal (w niektorych srodowiskach trzeba go ustawic).
- Uklad klawiatury: **US** albo **Polski (programisty)**.
- Obslugiwane menedzery pakietow: apt, dnf, pacman, zypper, apk; systemy rpm-ostree czesciowo.
- Lekki reset na chwile rozlacza siec (takze VPN).
