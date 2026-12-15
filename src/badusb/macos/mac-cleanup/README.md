# mac-cleanup – sprzatanie systemu macOS

Skrypt BadUSB, ktory otwiera Terminal (Spotlight), wpisuje skrypt
`mac_cleanup.sh` do `~/mac_cleanup.sh` i uruchamia go. Skrypt usuwa swoj plik
zaraz po starcie. Nie wymaga sudo.

Gotowy plik dla Flippera: [`badusb/macos/sprzatanie-mac.txt`](../../../../badusb/macos/sprzatanie-mac.txt)

## Co czysci

Bez pytania usuwa tylko dane, ktore odtworza sie same. Cache aplikacji i kosz
czysci dopiero po Twoim potwierdzeniu (`t`).

| Co | Jak |
|---|---|
| Homebrew (jesli zainstalowany) | `brew autoremove` (nieuzywane zaleznosci), `brew cleanup --prune=all` (stare wersje i pobrane paczki) |
| Xcode (jesli zainstalowany) | usuwa `~/Library/Developer/Xcode/DerivedData` (pliki posrednie kompilacji), `xcrun simctl delete unavailable` (niedostepne symulatory) |
| Podglad Quick Look | `qlmanage -r cache` |
| Logi programow | pliki w `~/Library/Logs` starsze niz 30 dni |
| Cache aplikacji | zawartosc `~/Library/Caches` – **tylko po potwierdzeniu**; katalogi chronione przez macOS sa pomijane |
| Kosz | przez Findera (`osascript`) – **tylko po potwierdzeniu** |

Na koncu skrypt wypisuje, ile miejsca zwolnil, oraz liczbe bledow.

## Budowanie

```bash
./build.sh
```

Tak samo jak w [`mac-update`](../mac-update/README.md): `build.sh` sprawdza
skladnie, pomija komentarze i puste linie i zamienia kazda linie na `STRING` +
`ENTER`. Skrypt nie moze zawierac znaku `!` ani tabulatorow.

## Wymagania i ograniczenia

- Uklad klawiatury na Macu: **ABC / U.S. / Polski Pro** (zwykly „Polski”
  przestawia znaki).
- Przy pierwszym podlaczeniu Flippera macOS moze pokazac „Asystenta
  klawiatury” – zamknij go.
- Domyslna powloka w Terminalu musi byc zsh albo bash (fish nie obsluguje
  heredoc `<<`).
- Przy oproznianiu kosza macOS moze zapytac, czy Terminal moze sterowac
  Finderem – zgodz sie, inaczej kosz nie zostanie oprozniony.
- Przed czyszczeniem cache zamknij programy – otwarte aplikacje moga po nim
  dzialac wolniej, dopoki nie odbuduja cache.
- Zwolnione miejsce moze pojawic sie z opoznieniem: APFS czasem oznacza je
  najpierw jako „do odzyskania” (purgeable).
- Nie usuwa lokalnych migawek Time Machine, pobranych plikow ani obrazow
  Dockera – to wymaga Twojej decyzji.
