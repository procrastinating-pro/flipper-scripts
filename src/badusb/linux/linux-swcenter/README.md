# linux-swcenter – naprawa centrum oprogramowania

Skrypt BadUSB, ktory otwiera terminal (Ctrl+Alt+T), wpisuje skompresowany
skrypt `linux_swcenter.sh` do `~/linux_swcenter.sh`, sprawdza jego sume SHA-256, uruchamia go i
usuwa po zakonczeniu. Haslo sudo wpisujesz sam, gdy terminal o nie poprosi.

Gotowy plik dla Flippera: [`badusb/linux/naprawa-centrum-oprogramowania-linux.txt`](../../../../badusb/linux/naprawa-centrum-oprogramowania-linux.txt)

## Co robi

Odpowiednik naprawy Sklepu Microsoft – gdy GNOME Software, KDE Discover, Snap Store albo
Menedzer programow Minta sie nie otwiera, nie pokazuje aplikacji albo nie instaluje.

| Krok | Co |
|---|---|
| Cache | zamkniecie centrum oprogramowania i usuniecie jego cache (`~/.cache/gnome-software`, `discover`, `mintinstall`) |
| Flatpak | `flatpak repair` (systemowy i uzytkownika), odswiezenie metadanych (`--appstream`), usuniecie nieuzywanych zaleznosci; brak Flathub – dodanie **po potwierdzeniu** |
| PackageKit | restart uslugi, `pkcon refresh force` |
| AppStream | `appstreamcli refresh-cache --force` |
| Snap | zawieszone operacje (`snap changes`) – przerwanie **po potwierdzeniu**; restart `snapd`, aktualizacja `snap-store` |

### Instalowane po potwierdzeniu

- `flatpak` – gdy go nie ma (w sesji graficznej).

## Budowanie

```bash
./build.sh
```

Wspolny generator dla Linuxa: [`../sh-payload.sh`](../sh-payload.sh).

## Wymagania i ograniczenia

- Skrot **Ctrl+Alt+T** musi otwierac terminal (w niektorych srodowiskach trzeba go ustawic).
- Uklad klawiatury: **US** albo **Polski (programisty)**.
