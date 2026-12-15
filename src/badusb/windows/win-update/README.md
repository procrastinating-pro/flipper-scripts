# win-update – aktualizacja systemu Windows

Skrypt BadUSB, ktory otwiera PowerShell (Win+R), wpisuje skompresowany skrypt
`win_update.ps1` do `%TEMP%`, sprawdza jego sume SHA-256 i uruchamia go.
Skrypt prosi o uprawnienia administratora (okno UAC – potwierdzasz sam),
aktualizuje system w nowym oknie i na koncu usuwa swoj plik.

Gotowy plik dla Flippera: [`badusb/windows/aktualizacja-windows.txt`](../../../../badusb/windows/aktualizacja-windows.txt)

## Co aktualizuje

| Krok | Jak |
|---|---|
| Windows Update | API Windows Update (COM): wyszukuje, pobiera i instaluje aktualizacje systemu, poprawki i sterowniki; pomija opcjonalne (podglad, aktualizacja do nowej wersji Windows) i wymagajace odpowiedzi uzytkownika |
| Aplikacje | `winget upgrade --all --silent` (jesli winget jest zainstalowany) |
| Sklep Microsoft | zleca sprawdzenie i instalacje aktualizacji aplikacji ze Sklepu (w tle) |
| Microsoft Defender | `Update-MpSignature` (jesli Defender jest aktywnym antywirusem) |

Na koncu skrypt wypisuje wynik kazdej aktualizacji, liczbe bledow i informacje,
czy trzeba zrestartowac komputer. Jesli tak, pyta o restart: po odpowiedzi `t`
restart nastepuje za 30 s (anulowanie: `shutdown /a`).

## Budowanie

```bash
./build.sh
```

Wspolny generator dla Windows: [`../ps-payload.sh`](../ps-payload.sh).

## Wymagania i ograniczenia

- Windows 10 lub 11, konto z uprawnieniami administratora (albo haslo
  administratora do okna UAC).
- Uklad klawiatury: **Polski (programisty)** albo **US**.
- Wyszukiwanie i instalacja aktualizacji moga trwac od kilku do kilkudziesieciu
  minut – nie wylaczaj komputera, dopoki skrypt nie skonczy.
- `winget` zamyka i aktualizuje uruchomione aplikacje (np. przegladarke) –
  zapisz wczesniej otwarte pliki.
- Aktualizacja do nowej wersji Windows (np. 23H2 -> 24H2) nie jest instalowana –
  zrob ja recznie w Ustawieniach > Windows Update.
