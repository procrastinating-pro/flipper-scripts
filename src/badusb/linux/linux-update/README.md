# linux-update – aktualizacja systemu Linux

Skrypt BadUSB, ktory otwiera terminal (Ctrl+Alt+T), wpisuje skrypt
`linux_update.sh` do `~/linux_update.sh`, uruchamia go i usuwa po zakonczeniu.
Haslo sudo wpisujesz sam, gdy terminal o nie poprosi.

Gotowy plik dla Flippera: [`badusb/linux/aktualizacja-linux.txt`](../../../../badusb/linux/aktualizacja-linux.txt)

## Co aktualizuje

| Rodzina systemow | Polecenia |
|---|---|
| Debian, Ubuntu, Mint, Pop!_OS | `apt-get update`, `full-upgrade -y`, `autoremove -y` |
| Fedora, RHEL, Rocky, Alma | `dnf -y upgrade --refresh` |
| Fedora Silverblue/Kinoite (atomic) | `rpm-ostree upgrade` |
| Arch, Manjaro, EndeavourOS | `pacman -Syu` (z potwierdzeniem, bez `--noconfirm`) |
| openSUSE Leap / Tumbleweed | `zypper refresh` + `update` / `dup` |
| Alpine | `apk update`, `apk upgrade` |
| Flatpak, Snap (jesli zainstalowane) | `flatpak update -y`, `snap refresh` |

Na koncu skrypt wypisuje podsumowanie (liczbe bledow) i informuje, czy trzeba
zrestartowac system: na Debianie/Ubuntu po fladze `/var/run/reboot-required`,
na innych systemach po zaktualizowanym jadrze.

## Budowanie

```bash
./build.sh
```

`build.sh` sprawdza skladnie, pomija komentarze i puste linie, a potem zamienia
kazda linie na `STRING` + `ENTER`. Skrypt nie moze zawierac znaku `!`, bo
interaktywny bash rozwija go jako historie, ani tabulatorow, bo te wywoluja
dopelnianie. `build.sh` przerywa budowanie, jesli je znajdzie.

## Wymagania i ograniczenia

- Ctrl+Alt+T musi otwierac terminal: dziala domyslnie w Ubuntu, Mincie i KDE.
  W Fedorze z GNOME, Arch itp. ustaw ten skrot samodzielnie w ustawieniach
  klawiatury.
- Domyslna powloka w terminalu musi byc bash albo zsh (fish nie obsluguje
  heredoc `<<`).
- Uklad klawiatury: **US** albo **Polski (programisty)**.
- Pakiety z konfliktami albo pytaniami o pliki konfiguracyjne (apt, pacman)
  czekaja na Twoja odpowiedz – nie zostawiaj komputera bez nadzoru.
