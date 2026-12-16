# linux-reporeset – naprawa repozytoriow i menedzera pakietow

Skrypt BadUSB, ktory otwiera terminal (Ctrl+Alt+T), wpisuje skompresowany
skrypt `linux_reporeset.sh` do `~/linux_reporeset.sh`, sprawdza jego sume SHA-256, uruchamia go i
usuwa po zakonczeniu. Haslo sudo wpisujesz sam, gdy terminal o nie poprosi.

Gotowy plik dla Flippera: [`badusb/linux/naprawa-repozytoriow-linux.txt`](../../../../badusb/linux/naprawa-repozytoriow-linux.txt)

## Co robi

Odpowiednik resetu Windows Update – gdy aktualizacja albo instalacja programow konczy sie bledem
(uszkodzone listy pakietow, brak klucza, niedzialajace repozytorium, zle mirrory).

| Krok | Co |
|---|---|
| Warunki | synchronizacja zegara (zly czas psuje podpisy), wolne miejsce w `/var`, DNS |
| Debian/Ubuntu | `apt-get update` z rozpoznaniem bledow; uszkodzone listy – usuniecie `/var/lib/apt/lists` i pobranie od nowa (**po potwierdzeniu**); brakujace/wygasle klucze (`NO_PUBKEY`, `EXPKEYSIG`) – informacja; niedzialajace repozytorium zewnetrzne (PPA itp.) – wylaczenie pliku zrodel (**po potwierdzeniu**, plik dostaje koncowke `.wylaczone`) |
| Fedora | `dnf clean all`, `dnf makecache`; niedzialajace repozytorium spoza Fedory – wylaczenie (**po potwierdzeniu**) |
| Arch, EndeavourOS | wybor 10 najszybszych mirrorow (`reflector`, **po potwierdzeniu**, kopia listy), odswiezenie kluczy (`archlinux-keyring`); przy bledach podpisow odbudowa kluczy pacmana (**po potwierdzeniu**) |
| Manjaro | `pacman-mirrors --fasttrack` (**po potwierdzeniu**), `manjaro-keyring` |
| openSUSE | `zypper clean -a`, `zypper refresh -f`; niedzialajace repozytorium – wylaczenie (**po potwierdzeniu**) |
| rpm-ostree | `rpm-ostree cleanup -m`, `refresh-md` |
| Flatpak | odswiezenie metadanych |

Oficjalne repozytoria dystrybucji nigdy nie sa wylaczane. Kluczy podpisow skrypt nie importuje
sam – to decyzja o zaufaniu, ktora musisz podjac Ty.

### Instalowane po potwierdzeniu

- `reflector` (Arch) – wybieranie dzialajacych mirrorow.

## Budowanie

```bash
./build.sh
```

Wspolny generator dla Linuxa: [`../sh-payload.sh`](../sh-payload.sh).

## Wymagania i ograniczenia

- Skrot **Ctrl+Alt+T** musi otwierac terminal (w niektorych srodowiskach trzeba go ustawic).
- Uklad klawiatury: **US** albo **Polski (programisty)**.
