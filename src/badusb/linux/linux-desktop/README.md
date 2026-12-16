# linux-desktop – restart pulpitu

Skrypt BadUSB, ktory otwiera terminal (Ctrl+Alt+T), wpisuje skompresowany
skrypt `linux_desktop.sh` do `~/linux_desktop.sh`, sprawdza jego sume SHA-256, uruchamia go i
usuwa po zakonczeniu. Nie wymaga hasla sudo.

Gotowy plik dla Flippera: [`badusb/linux/restart-pulpitu-linux.txt`](../../../../badusb/linux/restart-pulpitu-linux.txt)

## Co robi

Odpowiednik restartu Eksploratora Windows – gdy panel, pasek zadan lub ikony przestaja dzialac.
Okna programow zostaja otwarte.

| Krok | Co |
|---|---|
| Cache | miniatury (`~/.cache/thumbnails`), cache ikon (`gtk-update-icon-cache`, `icon-cache.kcache`), menu aplikacji (`update-desktop-database`, `kbuildsycoca`) |
| Menedzer plikow | zamkniecie Nautilusa, Nemo, Caja, Thunara, PCManFM (Dolphin zostaje otwarty) |
| KDE Plasma | restart `plasmashell` (usluga `plasma-plasmashell` albo `kquitapp`) |
| GNOME na X11 | restart GNOME Shell |
| GNOME na Waylandzie | restart nie jest mozliwy bez wylogowania – skrypt to mowi i liczy wlaczone rozszerzenia (czesta przyczyna zawieszen) |
| Cinnamon, XFCE, MATE, Budgie, LXQt | restart panelu / pulpitu |

## Budowanie

```bash
./build.sh
```

Wspolny generator dla Linuxa: [`../sh-payload.sh`](../sh-payload.sh).

## Wymagania i ograniczenia

- Skrot **Ctrl+Alt+T** musi otwierac terminal (w niektorych srodowiskach trzeba go ustawic).
- Uklad klawiatury: **US** albo **Polski (programisty)**.
- Skrypt musi dzialac w terminalu otwartym na pulpicie (sesja graficzna).
