# linux-cleanup – sprzatanie systemu Linux

Skrypt BadUSB, ktory otwiera terminal (Ctrl+Alt+T), wpisuje skrypt
`linux_cleanup.sh` do `~/linux_cleanup.sh`, uruchamia go i usuwa po zakonczeniu.
Haslo sudo wpisujesz sam, gdy terminal o nie poprosi.

Gotowy plik dla Flippera: [`badusb/linux/sprzatanie-linux.txt`](../../../../badusb/linux/sprzatanie-linux.txt)

## Co czysci

Skrypt usuwa tylko dane, ktore system i programy odtworza same. Jedyny wyjatek
to kosz – oproznia go dopiero po Twoim potwierdzeniu (`t`).

| Co | Polecenia |
|---|---|
| Debian, Ubuntu, Mint, Pop!_OS | `apt-get autoremove --purge` (nieuzywane zaleznosci i stare jadra), `apt-get clean` |
| Fedora, RHEL, Rocky, Alma | `dnf autoremove`, `dnf clean all` |
| Fedora Silverblue/Kinoite (atomic) | `rpm-ostree cleanup --base --repomd` |
| Arch, Manjaro, EndeavourOS | `paccache -rk2` i `paccache -ruk0` (z pakietu `pacman-contrib`), bez niego `pacman -Sc`; osierocone pakiety tylko wypisuje |
| openSUSE | `zypper clean --all` |
| Logi systemd | `journalctl --vacuum-time=4weeks --vacuum-size=500M` (zostaja ostatnie 4 tygodnie, najwyzej 500 MB) |
| Flatpak | `flatpak uninstall --unused` (nieuzywane srodowiska uruchomieniowe) |
| Snap | usuwa wylaczone, stare wersje pakietow |
| Miniatury | `~/.cache/thumbnails` |
| Kosz | `gio trash --empty` (albo usuniecie zawartosci `~/.local/share/Trash`) – **tylko po potwierdzeniu** |

Na koncu skrypt wypisuje, ile miejsca zwolnil na `/` (i w katalogu domowym,
jesli jest na osobnej partycji), oraz liczbe bledow.

## Budowanie

```bash
./build.sh
```

Tak samo jak w [`linux-update`](../linux-update/README.md): `build.sh` sprawdza
skladnie, pomija komentarze i puste linie i zamienia kazda linie na `STRING` +
`ENTER`. Skrypt nie moze zawierac znaku `!` ani tabulatorow.

## Wymagania i ograniczenia

- Ctrl+Alt+T musi otwierac terminal: dziala domyslnie w Ubuntu, Mincie i KDE.
  W Fedorze z GNOME, Arch itp. ustaw ten skrot samodzielnie.
- Domyslna powloka w terminalu musi byc bash albo zsh (fish nie obsluguje
  heredoc `<<`).
- Uklad klawiatury: **US** albo **Polski (programisty)**.
- Nie usuwa osieroconych pakietow w Archu ani obrazow Dockera – to wymaga
  Twojej decyzji (`sudo pacman -Rns $(pacman -Qdtq)`, `docker system prune`).
