#!/bin/bash
# Restart pulpitu Linux (odpowiednik restartu Eksploratora Windows):
#   restart panelu / powloki pulpitu (KDE Plasma, GNOME na X11, Cinnamon,
#   XFCE, MATE, Budgie), menedzera plikow, odbudowa cache ikon, miniatur
#   i menu aplikacji. Okna programow zostaja otwarte.
# Nie wymaga hasla sudo.
set -u
export PATH="$PATH:/usr/local/sbin:/usr/sbin:/sbin"
[ -r /etc/os-release ] && . /etc/os-release
pytaj() {
  printf '%s [t/N]: ' "$1"
  read -r odp || return 1
  case "$odp" in [tTyY]*) return 0 ;; esac
  return 1
}
pm=""
if [ -e /run/ostree-booted ]; then pm=ostree
elif command -v apt-get >/dev/null; then pm=apt
elif command -v dnf >/dev/null; then pm=dnf
elif command -v pacman >/dev/null; then pm=pacman
elif command -v zypper >/dev/null; then pm=zypper
elif command -v apk >/dev/null; then pm=apk
fi
zainstaluj() {
  case "$pm" in
    apt)
      # Jedno zepsute repozytorium (np. stare PPA) nie moze blokowac instalacji z pozostalych
      if ! sudo apt-get update -qq; then
        echo "   UWAGA: czesc repozytoriow nie dziala (wyzej) - instaluje z pozostalych."
        echo "   Naprawa repozytoriow: naprawa-repozytoriow-linux.txt"
      fi
      sudo apt-get install -y "$@" ;;
    dnf) sudo dnf install -y --setopt=skip_if_unavailable=True "$@" ;;
    pacman) sudo pacman -S --needed --noconfirm "$@" ;;
    zypper) sudo zypper --non-interactive install "$@" ;;
    apk) sudo apk add "$@" ;;
    ostree) echo "   System niezmienny (rpm-ostree): sudo rpm-ostree install $* i restart"; return 1 ;;
    *) echo "   Nieznany menedzer pakietow - zainstaluj recznie: $*"; return 1 ;;
  esac
}
# wymagaj KOMENDA "do czego" [apt=PAKIET dnf=PAKIET ...]  (domyslny pakiet = komenda, kilka: a+b)
wymagaj() {
  local kom=$1 opis=$2 pak=$1 p
  shift 2
  command -v "$kom" >/dev/null && return 0
  for p in "$@"; do case "$p" in "$pm="*) pak=${p#*=} ;; esac; done
  pak=${pak//+/ }
  echo "   Brak programu $kom ($opis)."
  pytaj "   Zainstalowac pakiet: $pak?" || return 1
  # shellcheck disable=SC2086
  zainstaluj $pak && command -v "$kom" >/dev/null
}
de="${XDG_CURRENT_DESKTOP:-}${DESKTOP_SESSION:+:$DESKTOP_SESSION}"
sesja=${XDG_SESSION_TYPE:-?}
echo "== Restart pulpitu: ${PRETTY_NAME:-Linux}, ${XDG_CURRENT_DESKTOP:-nieznany} ($sesja) =="
if [ -z "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]; then
  echo "BLAD: brak sesji graficznej - uruchom skrypt w terminalu na pulpicie"; exit 1
fi
# Program uruchomiony w tle, odlaczony od terminala (przezyje jego zamkniecie)
w_tle() { setsid -f "$@" >/dev/null 2>&1 < /dev/null; }

echo
echo "-> Cache miniatur, ikon i menu"
[ -d "$HOME/.cache/thumbnails" ] && rm -rf "$HOME/.cache/thumbnails" && echo "   miniatury usuniete (odbuduja sie same)"
rm -f "$HOME"/.cache/icon-cache.kcache "$HOME"/.cache/ksycoca* 2>/dev/null
if command -v gtk-update-icon-cache >/dev/null; then
  for d in "$HOME"/.local/share/icons/*/; do [ -f "$d/index.theme" ] && gtk-update-icon-cache -f -q "$d" 2>/dev/null; done
fi
command -v update-desktop-database >/dev/null && update-desktop-database -q "$HOME/.local/share/applications" 2>/dev/null
command -v kbuildsycoca6 >/dev/null && kbuildsycoca6 --noincremental >/dev/null 2>&1
command -v kbuildsycoca5 >/dev/null && kbuildsycoca5 --noincremental >/dev/null 2>&1
echo "   cache ikon i menu aplikacji odbudowany"

echo
echo "-> Menedzer plikow"
for fm in nautilus nemo caja thunar pcmanfm pcmanfm-qt; do
  if pgrep -x "$fm" >/dev/null; then
    case "$fm" in
      nautilus|nemo|caja) "$fm" -q >/dev/null 2>&1 ;;
      thunar) thunar -q >/dev/null 2>&1 ;;
      *) pkill -x "$fm" ;;
    esac
    echo "   $fm zamkniety (otworzy sie od nowa przy nastepnym uzyciu)"
  fi
done
pgrep -x dolphin >/dev/null && echo "   dolphin: zostawiam otwarty (zamknij i otworz go sam, jesli sie zawiesil)"

echo
echo "-> Panel i powloka pulpitu"
ok=1
case "$de" in
  *KDE*|*plasma*)
    if systemctl --user is-active -q plasma-plasmashell.service 2>/dev/null; then
      systemctl --user restart plasma-plasmashell.service && echo "   plasmashell zrestartowany"
    else
      { kquitapp6 plasmashell || kquitapp5 plasmashell || pkill -x plasmashell; } >/dev/null 2>&1
      sleep 2; w_tle plasmashell; echo "   plasmashell uruchomiony ponownie"
    fi ;;
  *GNOME*|*ubuntu*|*Unity*|*Pantheon*)
    if [ "$sesja" = x11 ]; then
      pkill -QUIT -x gnome-shell && echo "   GNOME Shell zrestartowany (X11)"
    else
      echo "   GNOME na Waylandzie nie pozwala zrestartowac powloki bez wylogowania."
      echo "   Gdy pasek lub ikony nadal nie dzialaja: wyloguj sie i zaloguj ponownie."
      if command -v gnome-extensions >/dev/null; then
        n=$(gnome-extensions list --enabled 2>/dev/null | wc -l)
        [ "$n" -gt 0 ] && echo "   Wlaczone rozszerzenia GNOME: $n - czesta przyczyna zawieszen (wylacz je w aplikacji Rozszerzenia)."
      fi
      ok=0
    fi ;;
  *Cinnamon*|*X-Cinnamon*)
    if command -v cinnamon-dbus-command >/dev/null; then cinnamon-dbus-command RestartCinnamon 1 >/dev/null 2>&1
    else w_tle cinnamon --replace; fi
    echo "   Cinnamon zrestartowany" ;;
  *XFCE*)
    xfce4-panel -r >/dev/null 2>&1 && echo "   panel XFCE zrestartowany"
    pgrep -x xfdesktop >/dev/null && { xfdesktop --quit >/dev/null 2>&1; sleep 1; w_tle xfdesktop; echo "   pulpit XFCE zrestartowany"; } ;;
  *MATE*)
    w_tle mate-panel --replace; echo "   panel MATE zrestartowany" ;;
  *Budgie*)
    w_tle budgie-panel --replace; echo "   panel Budgie zrestartowany" ;;
  *LXQt*)
    pkill -x lxqt-panel; sleep 1; w_tle lxqt-panel; echo "   panel LXQt zrestartowany" ;;
  *)
    echo "   nieznane srodowisko ($de) - zrestartowano tylko cache i menedzer plikow"; ok=0 ;;
esac

echo
if [ "$ok" -eq 1 ]; then echo "== Gotowe: pulpit zrestartowany =="
else echo "== Gotowe: cache odbudowany (restart powloki niedostepny - patrz wyzej) =="; fi
echo "Ikony i miniatury moga przez chwile ladowac sie wolniej."
