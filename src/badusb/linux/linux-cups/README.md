# linux-cups – reset kolejki drukarki (CUPS)

Skrypt BadUSB, ktory otwiera terminal (Ctrl+Alt+T), wpisuje skompresowany
skrypt `linux_cups.sh` do `~/linux_cups.sh`, sprawdza jego sume SHA-256, uruchamia go i
usuwa po zakonczeniu. Haslo sudo wpisujesz sam, gdy terminal o nie poprosi.

Gotowy plik dla Flippera: [`badusb/linux/reset-drukarki-linux.txt`](../../../../badusb/linux/reset-drukarki-linux.txt)

## Co robi

| Krok | Co |
|---|---|
| CUPS | brak – **instalacja po potwierdzeniu**; usluga nie dziala – uruchomienie i wlaczenie przy starcie (**po potwierdzeniu**) |
| Drukarki przed resetem | nazwa, stan, liczba zadan, drukarka domyslna |
| Kolejka | `cancel -a`, zatrzymanie CUPS, usuniecie plikow z `/var/spool/cups` |
| Uruchomienie | start CUPS |
| Wstrzymane drukarki | `cupsenable`, `cupsaccept` – drukarka po bledzie czesto zostaje wstrzymana |
| Strona testowa | na drukarce domyslnej – **tylko po potwierdzeniu** |

### Instalowane po potwierdzeniu

- `cups` (na Archu tez `cups-filters`).

## Budowanie

```bash
./build.sh
```

Wspolny generator dla Linuxa: [`../sh-payload.sh`](../sh-payload.sh).

## Wymagania i ograniczenia

- Skrot **Ctrl+Alt+T** musi otwierac terminal (w niektorych srodowiskach trzeba go ustawic).
- Uklad klawiatury: **US** albo **Polski (programisty)**.
- Usuwa **wszystkie** zadania w kolejce, tez te, ktore jeszcze czekaja na wydruk.
