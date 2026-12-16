# =============================================================================
#  win_repair.ps1 - naprawa plikow systemowych Windows:
#    1. obraz systemu (DISM): skan, a przy uszkodzeniach naprawa z Windows Update
#    2. pliki systemowe (SFC /scannow), wynik odczytany z CBS.log
#    3. skan dysku systemowego online (chkdsk /scan), naprawa po restarcie
#       tylko po potwierdzeniu
#  Wymaga uprawnien administratora - sam prosi o nie oknem UAC.
#  Po zakonczeniu usuwa swoj plik; jesli trzeba, proponuje restart.
#  Tylko znaki ASCII: Windows PowerShell 5.1 czyta pliki bez BOM jako ANSI.
# =============================================================================
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'

$isAdm = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
  [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdm) {
  Write-Host 'Naprawa wymaga uprawnien administratora - potwierdz w oknie UAC.' -ForegroundColor Yellow
  try {
    Start-Process -FilePath powershell.exe -Verb RunAs -ErrorAction Stop -ArgumentList @(
      '-NoProfile', '-ExecutionPolicy', 'Bypass', '-NoExit', '-File', ('"{0}"' -f $PSCommandPath))
    Write-Host 'Naprawa dziala w nowym oknie (administrator). To okno mozna zamknac.' -ForegroundColor Green
  } catch {
    Write-Host 'BLAD: brak zgody na uprawnienia administratora - naprawa przerwana.' -ForegroundColor Red
    Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue
  }
  return
}

try { $Host.UI.RawUI.WindowTitle = 'Naprawa Windows' } catch {}
$cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue
$osn = (Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue).Caption
Write-Host ("== Naprawa: {0} {1} (build {2}.{3}) ==" -f $osn, $cv.DisplayVersion, $cv.CurrentBuild, $cv.UBR)
Write-Host 'Calosc trwa zwykle 15-45 minut. Nie wylaczaj komputera, dopoki skrypt nie skonczy.' -ForegroundColor DarkGray

$script:bledy = 0
$script:restart = $false
$script:wyniki = New-Object System.Collections.ArrayList
$sysDrive = $env:SystemDrive.TrimEnd(':')

function Krok([string]$Nazwa, [scriptblock]$Blok) {
  Write-Host ''
  Write-Host "-> $Nazwa" -ForegroundColor Cyan
  $t0 = Get-Date
  try { & $Blok } catch {
    Write-Host "BLAD: $Nazwa - $($_.Exception.Message)" -ForegroundColor Red
    Wynik 'BLAD' $Nazwa $_.Exception.Message
    $script:bledy++
  }
  Write-Host ('   ({0:h\:mm\:ss})' -f ((Get-Date) - $t0)) -ForegroundColor DarkGray
}
function Wynik([string]$Stan, [string]$Co, [string]$Opis) {
  [void]$script:wyniki.Add([pscustomobject]@{ Stan = $Stan; Co = $Co; Opis = $Opis })
}
function Pytaj([string]$Tekst) {
  try { while ([Console]::KeyAvailable) { [void][Console]::ReadKey($true) } } catch {}
  (Read-Host $Tekst) -match '^[tTyY]'
}
function Test-RebootPending {
  (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') -or
  (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending')
}
# Linie [SR] z CBS.log zapisane od $Od (CBS.log jest zawsze po angielsku; plik bywa otwarty przez system)
function Get-SfcLines([datetime]$Od) {
  $log = Join-Path $env:SystemRoot 'Logs\CBS\CBS.log'
  $out = New-Object System.Collections.ArrayList
  if (-not (Test-Path -LiteralPath $log)) { return $out }
  $fs = [IO.File]::Open($log, 'Open', 'Read', 'ReadWrite, Delete')
  $sr = New-Object IO.StreamReader($fs)
  try {
    while ($null -ne ($l = $sr.ReadLine())) {
      if (-not $l.Contains('[SR]') -or $l.Length -lt 19) { continue }
      $t = [datetime]::MinValue
      if ([datetime]::TryParseExact($l.Substring(0, 19), 'yyyy-MM-dd HH:mm:ss',
          [Globalization.CultureInfo]::InvariantCulture, 'None', [ref]$t) -and $t -ge $Od) {
        [void]$out.Add($l)
      }
    }
  } finally { $sr.Close() }
  $out
}
# Nazwa pliku z linii [SR]: "\??\C:\Windows\...\plik.dll" albo [l:..]"plik.dll"
function Get-SfcFile([string]$Line) {
  if ($Line -match '\\\?\?\\(\S+)') { return $Matches[1] }
  if ($Line -match '\]"([^"]+)"') { return $Matches[1] }
  ($Line -replace '^.*\[SR\]\s*', '')
}

# Nie usypiaj komputera w trakcie (ES_CONTINUOUS | ES_SYSTEM_REQUIRED)
try {
  Add-Type -Namespace WinRep -Name Power -ErrorAction Stop -MemberDefinition `
    '[DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint esFlags);'
  [void][WinRep.Power]::SetThreadExecutionState([uint32]2147483649)
} catch {}

$bat = Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue | Select-Object -First 1
if ($bat -and $bat.BatteryStatus -eq 1) {
  Write-Host ''
  Write-Host "UWAGA: laptop dziala na baterii ($($bat.EstimatedChargeRemaining)%) - podlacz zasilacz." -ForegroundColor Yellow
}

if (Test-RebootPending) {
  Write-Host ''
  Write-Host 'UWAGA: system czeka na restart po aktualizacjach. DISM i SFC moga wtedy odmowic naprawy.' -ForegroundColor Yellow
  if (Pytaj 'Uruchomic ponownie teraz (potem uruchom skrypt jeszcze raz)? [t/N]') {
    Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue
    & shutdown.exe /r /t 30 /c 'Restart przed naprawa systemu (anuluj: shutdown /a)'
    Write-Host 'Restart za 30 s. Zapisz otwarte pliki. Anulowanie: shutdown /a'
    return
  }
  Write-Host '   Kontynuuje bez restartu.'
}

# ------------------------------------------------------------- 1. DISM ---
$script:obraz = ''
Krok 'Obraz systemu - skan (DISM /ScanHealth, 5-15 minut)' {
  $ProgressPreference = 'Continue'
  $script:obraz = "$((Repair-WindowsImage -Online -ScanHealth -ErrorAction Stop).ImageHealthState)"
  switch ($script:obraz) {
    'Healthy' { Write-Host '   Obraz systemu jest sprawny' -ForegroundColor Green; Wynik 'OK' 'Obraz systemu (DISM)' 'bez uszkodzen' }
    'Repairable' { Write-Host '   Znaleziono uszkodzenia - mozna je naprawic' -ForegroundColor Yellow }
    default {
      Write-Host "   Stan obrazu: $($script:obraz) - nie da sie go naprawic w ten sposob" -ForegroundColor Red
      Wynik 'BLAD' 'Obraz systemu (DISM)' "stan $($script:obraz) - potrzebna naprawa przez instalacje w miejscu (obraz ISO, setup.exe)"
      $script:bledy++
    }
  }
}

if ($script:obraz -eq 'Repairable') {
  Krok 'Obraz systemu - naprawa (DISM /RestoreHealth, pobiera pliki z Windows Update, 10-30 minut)' {
    $ProgressPreference = 'Continue'
    try {
      $r = Repair-WindowsImage -Online -RestoreHealth -ErrorAction Stop
    } catch {
      $m = $_.Exception.Message
      if ($m -match '800f081f|800f0906|800f0907|800f0950') {
        throw "nie udalo sie pobrac plikow zrodlowych (sprawdz internet; bez niego potrzebny obraz ISO i DISM /Source) - $m"
      }
      throw
    }
    $st = "$($r.ImageHealthState)"
    $script:obraz = $st
    if ($st -eq 'Healthy') {
      Write-Host '   Obraz systemu naprawiony' -ForegroundColor Green
      Wynik 'NAPR' 'Obraz systemu (DISM)' 'uszkodzenia naprawione'
    } else {
      Write-Host "   Po naprawie stan obrazu: $st" -ForegroundColor Red
      Wynik 'BLAD' 'Obraz systemu (DISM)' "po naprawie stan $st"
      $script:bledy++
    }
    if ($r.RestartNeeded) { $script:restart = $true }
  }
}

# -------------------------------------------------------------- 2. SFC ---
Krok 'Pliki systemowe (sfc /scannow, 5-20 minut)' {
  $od = (Get-Date).AddSeconds(-5)
  & sfc.exe /scannow
  $kod = $LASTEXITCODE
  Write-Host ''
  $lines = @(Get-SfcLines $od)
  if (-not $lines.Count) {
    throw "brak wyniku SFC w CBS.log (kod wyjscia $kod) - sprawdz komunikat SFC powyzej"
  }
  $napr = @($lines | Where-Object { $_ -match 'Repairing corrupted file|Repaired file' } |
      ForEach-Object { Get-SfcFile $_ } | Sort-Object -Unique)
  $nie = @($lines | Where-Object { $_ -match 'Cannot repair member file|Could not reproject corrupted file' } |
      ForEach-Object { Get-SfcFile $_ } | Sort-Object -Unique)
  $done = @($lines | Where-Object { $_ -match 'Verify complete' }).Count -gt 0

  if ($napr.Count -or $nie.Count) {
    $plik = Join-Path ([Environment]::GetFolderPath('Desktop')) 'sfcdetails.txt'
    try { $lines | Set-Content -LiteralPath $plik -Encoding UTF8 -ErrorAction Stop; Write-Host "   Szczegoly: $plik" } catch {}
  }
  foreach ($f in ($napr | Select-Object -First 5)) { Write-Host "   naprawiono: $f" -ForegroundColor Yellow }
  foreach ($f in ($nie | Select-Object -First 5)) { Write-Host "   NIE naprawiono: $f" -ForegroundColor Red }

  if ($nie.Count) {
    $msg = "nie naprawiono plikow: $($nie.Count)"
    if ($script:obraz -ne 'Healthy') { $msg += ' (najpierw musi sie udac naprawa obrazu DISM)' }
    else { $msg += ' (uruchom skrypt ponownie po restarcie)' }
    Wynik 'BLAD' 'Pliki systemowe (SFC)' $msg
    $script:bledy++
    $script:restart = $true
  } elseif ($napr.Count) {
    Wynik 'NAPR' 'Pliki systemowe (SFC)' "naprawiono plikow: $($napr.Count) - po restarcie warto uruchomic skrypt jeszcze raz"
    $script:restart = $true
  } elseif ($done) {
    Write-Host '   Nie znaleziono naruszen integralnosci' -ForegroundColor Green
    Wynik 'OK' 'Pliki systemowe (SFC)' 'bez naruszen integralnosci'
  } else {
    throw "SFC nie dokonczyl weryfikacji (kod wyjscia $kod) - sprawdz komunikat SFC powyzej"
  }
}

# ------------------------------------------------------------- 3. DYSK ---
Krok "Dysk systemowy $($sysDrive): - skan online (chkdsk /scan, kilka minut)" {
  $vol = Get-Volume -DriveLetter $sysDrive -ErrorAction Stop
  if ($vol.FileSystem -ne 'NTFS') { Write-Host "   system plikow $($vol.FileSystem) - pomijam"; return }
  $st = "$(Repair-Volume -DriveLetter $sysDrive -Scan -ErrorAction Stop)"
  if ($st -eq 'NoErrorsFound') {
    Write-Host '   Nie znaleziono bledow' -ForegroundColor Green
    Wynik 'OK' "Dysk $($sysDrive):" 'bez bledow systemu plikow'
    return
  }
  Write-Host "   Wynik skanu: $st" -ForegroundColor Yellow
  if (Pytaj '   Zaplanowac naprawe dysku przy nastepnym uruchomieniu (chkdsk przed logowaniem, do kilkudziesieciu minut)? [t/N]') {
    & fsutil.exe dirty set "$($sysDrive):" | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "fsutil zakonczyl sie kodem $LASTEXITCODE" }
    Write-Host '   Naprawa zaplanowana na nastepny restart'
    Wynik 'NAPR' "Dysk $($sysDrive):" "$st - naprawa zaplanowana przy restarcie"
    $script:restart = $true
  } else {
    Wynik 'UWAGA' "Dysk $($sysDrive):" "$st - napraw recznie: chkdsk $($sysDrive): /spotfix albo /f (wymaga restartu)"
  }
}

try { [void][WinRep.Power]::SetThreadExecutionState([uint32]2147483648) } catch {}

# ----------------------------------------------------------- RAPORT ---
if (Test-RebootPending) { $script:restart = $true }
Write-Host ''
Write-Host '== Podsumowanie ==' -ForegroundColor White
$kolory = @{ OK = 'Green'; NAPR = 'Yellow'; UWAGA = 'Yellow'; BLAD = 'Red' }
foreach ($w in $script:wyniki) {
  Write-Host ('  [{0,-5}] {1}: {2}' -f $w.Stan, $w.Co, $w.Opis) -ForegroundColor $kolory[$w.Stan]
}
Write-Host ''
if ($script:restart) { Write-Host 'UWAGA: wymagany restart systemu' -ForegroundColor Yellow }
if ($script:bledy -eq 0) { Write-Host '== Gotowe: naprawa zakonczona ==' -ForegroundColor Green }
else { Write-Host "== Zakonczono z bledami: $($script:bledy) ==" -ForegroundColor Red }

Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue

if ($script:restart -and (Pytaj 'Uruchomic ponownie teraz? [t/N]')) {
  & shutdown.exe /r /t 30 /c 'Restart po naprawie systemu (anuluj: shutdown /a)'
  Write-Host 'Restart za 30 s. Zapisz otwarte pliki. Anulowanie: shutdown /a'
}
