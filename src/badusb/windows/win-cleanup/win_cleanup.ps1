# =============================================================================
#  win_cleanup.ps1 - sprzatanie Windows:
#    pliki tymczasowe (uzytkownika i systemu), pobrane pliki Windows Update,
#    cache Optymalizacji dostarczania, magazyn skladnikow (DISM), stare zrzuty
#    awarii i raporty bledow; kosz tylko po potwierdzeniu.
#  Usuwa wylacznie dane, ktore system i programy odtworza same.
#  Prosi o uprawnienia administratora oknem UAC; bez nich czysci tylko pliki
#  tymczasowe uzytkownika i kosz. Po zakonczeniu usuwa swoj plik.
#  Tylko znaki ASCII: Windows PowerShell 5.1 czyta pliki bez BOM jako ANSI.
# =============================================================================
param([switch]$NoElevate)

$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
$self = $PSCommandPath

$isAdm = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
  [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdm -and -not $NoElevate) {
  Write-Host 'Pelne sprzatanie wymaga uprawnien administratora - potwierdz w oknie UAC.' -ForegroundColor Yellow
  try {
    Start-Process -FilePath powershell.exe -Verb RunAs -ErrorAction Stop -ArgumentList @(
      '-NoProfile', '-ExecutionPolicy', 'Bypass', '-NoExit', '-File', ('"{0}"' -f $self))
    Write-Host 'Sprzatanie dziala w nowym oknie (administrator). To okno mozna zamknac.' -ForegroundColor Green
    return
  } catch {
    Write-Host 'Brak zgody - czyszcze tylko pliki tymczasowe uzytkownika i kosz.' -ForegroundColor Yellow
  }
}

try { $Host.UI.RawUI.WindowTitle = 'Sprzatanie Windows' } catch {}
$osn = (Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue).Caption
Write-Host "== Sprzatanie: $osn ==" -ForegroundColor White

$script:bledy = 0
$sysDrive = $env:SystemDrive.TrimEnd(':')

function Krok([string]$Nazwa, [scriptblock]$Blok) {
  Write-Host ''
  Write-Host "-> $Nazwa" -ForegroundColor Cyan
  try { & $Blok } catch {
    Write-Host "BLAD: $Nazwa - $($_.Exception.Message)" -ForegroundColor Red
    $script:bledy++
  }
}
function Format-Size($bytes) {
  $b = [double]$bytes
  if ($b -ge 1GB) { '{0:N1} GB' -f ($b / 1GB) } else { '{0:N0} MB' -f ($b / 1MB) }
}
function Get-Free { [double](Get-PSDrive -Name $sysDrive -ErrorAction SilentlyContinue).Free }
function Test-RebootPending {
  (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') -or
  (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending')
}
# Usuwa pliki starsze niz $Days dni (zablokowane pomija), potem puste stare katalogi
function Remove-Old([string]$Path, [int]$Days) {
  if (-not (Test-Path -LiteralPath $Path)) { Write-Host '   brak katalogu - pomijam'; return }
  $lim = (Get-Date).AddDays(-$Days)
  $n = 0; $bytes = 0; $locked = 0
  # Wiek katalogow sprawdzany przed usuwaniem plikow (usuniecie pliku zmienia date katalogu)
  $oldDirs = @(Get-ChildItem -LiteralPath $Path -Recurse -Force -Directory -ErrorAction SilentlyContinue |
      Where-Object { $_.LastWriteTime -lt $lim } | Sort-Object { $_.FullName.Length } -Descending)
  Get-ChildItem -LiteralPath $Path -Recurse -Force -File -ErrorAction SilentlyContinue |
    Where-Object { $_.LastWriteTime -lt $lim -and $_.FullName -ne $self } | ForEach-Object {
      $len = $_.Length
      try { Remove-Item -LiteralPath $_.FullName -Force -ErrorAction Stop; $n++; $bytes += $len } catch { $locked++ }
    }
  foreach ($d in $oldDirs) {
    if (-not (Get-ChildItem -LiteralPath $d.FullName -Force -ErrorAction SilentlyContinue)) {
      Remove-Item -LiteralPath $d.FullName -Force -ErrorAction SilentlyContinue
    }
  }
  $msg = '   usunieto {0} plikow ({1})' -f $n, (Format-Size $bytes)
  if ($locked) { $msg += ", pominieto $locked uzywanych" }
  Write-Host $msg
}

$przed = Get-Free
$restartPending = Test-RebootPending

Krok 'Pliki tymczasowe uzytkownika (starsze niz 1 dzien)' { Remove-Old $env:TEMP 1 }
Krok 'Stare zrzuty awarii programow (starsze niz 30 dni)' { Remove-Old (Join-Path $env:LOCALAPPDATA 'CrashDumps') 30 }

if ($isAdm) {
  Krok 'Pliki tymczasowe systemu (starsze niz 1 dzien)' { Remove-Old (Join-Path $env:SystemRoot 'Temp') 1 }

  Krok 'Pobrane pliki Windows Update' {
    if ($restartPending -or (Get-Process -Name TiWorker, TrustedInstaller -ErrorAction SilentlyContinue)) {
      Write-Host '   Trwa instalacja aktualizacji albo czeka restart - pomijam (uruchom ponownie po restarcie)' -ForegroundColor Yellow
      return
    }
    $svc = 'wuauserv', 'bits'
    Stop-Service -Name $svc -Force -ErrorAction Stop
    try { Remove-Old (Join-Path $env:SystemRoot 'SoftwareDistribution\Download') 0 }
    finally { Start-Service -Name $svc -ErrorAction SilentlyContinue }
  }

  Krok 'Cache Optymalizacji dostarczania' {
    if (-not (Get-Command Delete-DeliveryOptimizationCache -ErrorAction SilentlyContinue)) { Write-Host '   niedostepne - pomijam'; return }
    Delete-DeliveryOptimizationCache -Force -ErrorAction Stop
    Write-Host '   wyczyszczono'
  }

  Krok 'Stare zrzuty pamieci i raporty bledow (starsze niz 30 dni)' {
    Remove-Old (Join-Path $env:SystemRoot 'Minidump') 30
    $mem = Join-Path $env:SystemRoot 'MEMORY.DMP'
    if ((Test-Path -LiteralPath $mem) -and (Get-Item -LiteralPath $mem).LastWriteTime -lt (Get-Date).AddDays(-30)) {
      Write-Host ('   MEMORY.DMP ({0})' -f (Format-Size (Get-Item -LiteralPath $mem).Length))
      Remove-Item -LiteralPath $mem -Force -ErrorAction Stop
    }
    foreach ($d in 'ReportArchive', 'ReportQueue') { Remove-Old (Join-Path $env:ProgramData "Microsoft\Windows\WER\$d") 30 }
  }

  Krok 'Magazyn skladnikow Windows (DISM, moze potrwac kilkanascie minut)' {
    if ($restartPending) { Write-Host '   Czeka restart po aktualizacjach - pomijam (uruchom ponownie po restarcie)' -ForegroundColor Yellow; return }
    & Dism.exe /Online /Cleanup-Image /StartComponentCleanup
    if ($LASTEXITCODE -ne 0) { throw "DISM zakonczyl sie kodem $LASTEXITCODE" }
  }
}

Krok 'Kosz' {
  $items = @()
  try { $items = @((New-Object -ComObject Shell.Application).NameSpace(10).Items()) } catch {}
  if (-not $items.Count) { Write-Host '   kosz jest pusty'; return }
  $size = 0
  foreach ($it in $items) { try { $size += [double]$it.ExtendedProperty('Size') } catch {} }
  try { while ([Console]::KeyAvailable) { [void][Console]::ReadKey($true) } } catch {}
  $a = Read-Host ("   Oproznic kosz ({0} elementow, {1})? Plikow nie da sie potem odzyskac. [t/N]" -f $items.Count, (Format-Size $size))
  if ($a -match '^[tTyY]') {
    Clear-RecycleBin -Force -ErrorAction SilentlyContinue
    Write-Host '   kosz oprozniony'
  } else { Write-Host '   kosz pozostawiony' }
}

$wold = Join-Path "$($sysDrive):\" 'Windows.old'
if ($isAdm -and (Test-Path -LiteralPath $wold)) {
  Write-Host ''
  Write-Host 'INFO: jest folder Windows.old (poprzednia wersja systemu). Usuniesz go w Ustawienia > System >' -ForegroundColor Cyan
  Write-Host '      Pamiec > Pliki tymczasowe > Poprzednie instalacje systemu Windows (stracisz mozliwosc powrotu).' -ForegroundColor Cyan
}

$po = Get-Free
Write-Host ''
if ($przed -gt 0 -and $po -gt 0) {
  Write-Host ('Zwolniono na {0}: {1} (wolne: {2})' -f "$($sysDrive):", (Format-Size ([math]::Max(0, $po - $przed))), (Format-Size $po))
}
if (-not $isAdm) { Write-Host 'Bez uprawnien administratora pominieto pliki systemowe.' -ForegroundColor Yellow }
if ($script:bledy -eq 0) { Write-Host '== Gotowe: system posprzatany ==' -ForegroundColor Green }
else { Write-Host "== Zakonczono z bledami: $($script:bledy) ==" -ForegroundColor Red }

Remove-Item -LiteralPath $self -Force -ErrorAction SilentlyContinue
