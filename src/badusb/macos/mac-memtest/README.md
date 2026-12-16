# mac-memtest – test pamieci RAM

Skrypt BadUSB, ktory otwiera Terminal (Spotlight), wpisuje skompresowany
skrypt `mac_memtest.sh` do `~/mac_memtest.sh`, sprawdza jego sume SHA-256, uruchamia go
systemowym `/bin/bash` i usuwa po zakonczeniu. Haslo sudo jest potrzebne do testu memtester.

Gotowy plik dla Flippera: [`badusb/macos/test-ramu-mac.txt`](../../../../badusb/macos/test-ramu-mac.txt)

## Co robi

| Krok | Co |
|---|---|
| Pamiec | `system_profiler SPMemoryDataType`, swap, obciazenie pamieci |
| Raporty panic | liczba awarii jadra z 90 dni i ile z nich wskazuje na pamiec |
| 1 – test w systemie | `memtester` na czesci wolnej pamieci (domyslnie 60%, najwyzej 4 GB – mozna podac wlasna ilosc), 1 przebieg |
| 2 – Diagnostyka Apple | instrukcja pelnego testu sprzetu przy starcie (Apple Silicon: przycisk zasilania + Cmd+D; Intel: klawisz D), kody PPM; wylaczenie Maca po potwierdzeniu |

### Instalowane po potwierdzeniu

- `memtester` przez Homebrew (a gdy nie ma Homebrew – najpierw Homebrew).

## Budowanie

```bash
./build.sh
```

Wspolny generator dla macOS: [`../sh-payload.sh`](../sh-payload.sh).

## Wymagania i ograniczenia

- macOS 11 lub nowszy; uklad klawiatury **ABC / U.S. / Polski Pro**.
- Test w dzialajacym systemie nie obejmuje calej pamieci. Pelny test: Diagnostyka Apple.
