# linux-audio – reset dzwieku

Skrypt BadUSB, ktory otwiera terminal (Ctrl+Alt+T), wpisuje skompresowany
skrypt `linux_audio.sh` do `~/linux_audio.sh`, sprawdza jego sume SHA-256, uruchamia go i
usuwa po zakonczeniu. Haslo sudo jest potrzebne tylko przy instalacji brakujacych pakietow.

Gotowy plik dla Flippera: [`badusb/linux/reset-dzwieku-linux.txt`](../../../../badusb/linux/reset-dzwieku-linux.txt)

## Co robi

| Krok | Co |
|---|---|
| Karty dzwiekowe | lista z `/proc/asound/cards`; brak kart i bledy SOF w dzienniku – **instalacja firmware SOF po potwierdzeniu** (nowe laptopy z Intelem) |
| Serwer dzwieku | wykrycie PipeWire albo PulseAudio; wyjscia, domyslne wyjscie, glosnosc, wyciszenie |
| Wyciszenie / glosnosc | wlaczenie dzwieku i ustawienie 50% przy bardzo niskiej glosnosci – **po potwierdzeniu** |
| Restart | `wireplumber`, `pipewire`, `pipewire-pulse` albo `pulseaudio` (uslugi uzytkownika) |
| Ustawienia fabryczne | usuniecie zapamietanych ustawien (`~/.local/state/wireplumber`, pliki PulseAudio) – **po potwierdzeniu** |
| Dzwiek testowy | `pw-play` / `paplay` / `speaker-test` – **po potwierdzeniu** |

### Instalowane po potwierdzeniu

- `pactl` (`pulseaudio-utils`, na Archu `libpulse`) – sprawdzanie i ustawianie dzwieku,
- firmware SOF (`firmware-sof-signed`, `alsa-sof-firmware`, `sof-firmware`) – tylko gdy system nie widzi karty.

## Budowanie

```bash
./build.sh
```

Wspolny generator dla Linuxa: [`../sh-payload.sh`](../sh-payload.sh).

## Wymagania i ograniczenia

- Skrot **Ctrl+Alt+T** musi otwierac terminal (w niektorych srodowiskach trzeba go ustawic).
- Uklad klawiatury: **US** albo **Polski (programisty)**.
