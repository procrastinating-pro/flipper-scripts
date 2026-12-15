# mac-update – aktualizacja systemu macOS

Skrypt BadUSB, ktory otwiera Terminal (Spotlight), wpisuje skrypt
`mac_update.sh` do `~/mac_update.sh` i uruchamia go. Skrypt usuwa swoj plik
zaraz po starcie. Haslo do sudo wpisujesz sam, gdy Terminal o nie poprosi.

Gotowy plik dla Flippera: [`badusb/macos/aktualizacja-mac.txt`](../../../../badusb/macos/aktualizacja-mac.txt)

## Co aktualizuje

| Krok | Polecenia |
|---|---|
| Homebrew (jesli zainstalowany) | `brew update`, `brew upgrade`, `brew cleanup` |
| Aplikacje z App Store | `mas upgrade`, jesli zainstalowane jest narzedzie `mas` (`brew install mas`); bez niego skrypt tylko przypomina o App Store |
| System macOS | `softwareupdate -l`, potem `sudo softwareupdate -i -a` |

System jest aktualizowany na koncu, bo aktualizacje macOS koncza instalacje
podczas restartu. Jesli ktoras aktualizacja wymaga restartu, skrypt pyta,
czy uruchomic ponownie komputer teraz (`t` = tak).

## Budowanie

```bash
./build.sh
```

`build.sh` sprawdza skladnie, pomija komentarze i puste linie, a potem zamienia
kazda linie na `STRING` + `ENTER`. Skrypt nie moze zawierac znaku `!`, bo
interaktywny zsh i bash rozwijaja go jako historie, ani tabulatorow, bo te
wywoluja dopelnianie. `build.sh` przerywa budowanie, jesli je znajdzie.

## Wymagania i ograniczenia

- Konto administratora (sudo).
- Uklad klawiatury na Macu: **ABC / U.S. / Polski Pro** (zwykly „Polski”
  przestawia znaki).
- Przy pierwszym podlaczeniu Flippera macOS moze pokazac „Asystenta
  klawiatury” – zamknij go.
- Domyslna powloka w Terminalu musi byc zsh albo bash (fish nie obsluguje
  heredoc `<<`).
- Na Macu z Apple Silicon `softwareupdate` moze poprosic o haslo drugi raz
  (potwierdzenie wlasciciela woluminu) – to normalne.
- Aktualizacja do nowej wersji macOS (np. 14 -> 15) nie jest instalowana –
  zrob ja w Ustawieniach systemowych > Ogolne > Uaktualnienia.
