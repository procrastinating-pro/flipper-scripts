#!/bin/bash
# Wspolny generator plikow BadUSB dla skryptow PowerShell (Windows).
# Uzywany przez build.sh w podfolderach:  . ../ps-payload.sh
#   ps_payload ZRODLO.ps1 WYJSCIE.txt "Tytul" "argumenty skryptu"
#
# Flipper otwiera PowerShell przez Win+R, wylacza PSReadLine (szybsze wpisywanie,
# nic nie trafia do historii), wpisuje skrypt skompresowany gzip i zakodowany
# base64 jako kolejne linie $b+='...', zapisuje go do %TEMP%, sprawdza sume
# SHA-256 i dopiero wtedy uruchamia.

ps_payload() {
  local src=$1 out=$2 title=$3 args=$4 name sha b64
  name=$(basename "$src")

  # Windows PowerShell 5.1 czyta plik bez BOM jako ANSI - tylko ASCII
  if LC_ALL=C grep -nP '[^\x00-\x7F]' "$src"; then
    echo "BLAD: $src zawiera znaki spoza ASCII (patrz linie wyzej)" >&2
    return 1
  fi

  sha=$(sha256sum "$src" | awk '{print $1}')
  b64=$(gzip -9 -n -c "$src" | base64 -w 76)

  {
    echo "REM $title - Flipper Zero BadUSB"
    echo "REM Wygenerowano z $name ($(date +%F))${args:+, opcje: $args}"
    echo "REM Wymaga: Windows 10/11, uklad klawiatury Polski (programisty) albo US"
    echo "DELAY 1000"
    echo "GUI r"
    echo "DELAY 1000"
    echo "STRING powershell -NoProfile -NoExit -ExecutionPolicy Bypass"
    echo "ENTER"
    echo "DELAY 3000"
    echo 'STRING Remove-Module PSReadLine -ErrorAction SilentlyContinue; $b='"''"
    echo "ENTER"
    echo "DELAY 500"
    printf '%s\n' "$b64" | while IFS= read -r line; do
      echo "STRING \$b+='$line'"
      echo "ENTER"
    done
    echo "REM Dekodowanie do %TEMP%, weryfikacja sumy kontrolnej i uruchomienie"
    echo "STRING \$f=\"\$env:TEMP\\$name\"; \$g=[IO.Compression.GZipStream]::new([IO.MemoryStream]::new("
    echo "STRING [Convert]::FromBase64String(\$b)),[IO.Compression.CompressionMode]::Decompress); "
    echo "STRING \$o=[IO.File]::Create(\$f); \$g.CopyTo(\$o); \$o.Close(); "
    echo "STRING if((Get-FileHash \$f).Hash -eq '$sha'){cls; & \$f${args:+ $args}}"
    echo "STRING else{'BLAD: plik uszkodzony przy wpisywaniu - uruchom ponownie'}"
    echo "ENTER"
  } > "$out"

  echo "Zapisano $out ($(wc -l < "$out") linii, $(printf '%s' "$b64" | wc -c) znakow base64, sha256 ${sha:0:12}...)"
}
