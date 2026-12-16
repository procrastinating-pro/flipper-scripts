# =============================================================================
#  win_spooler.ps1 - reset kolejki drukarki:
#    drukarki i zadania w kolejce, zatrzymanie bufora wydruku (Spooler),
#    usuniecie zawieszonych zadan, ponowne uruchomienie, stan drukarek;
#    wlaczenie wylaczonej uslugi i strona testowa tylko po potwierdzeniu.
#  Wymaga uprawnien administratora - sam prosi o nie oknem UAC.
#  Po zakonczeniu usuwa swoj plik.
#  Tylko znaki ASCII: Windows PowerShell 5.1 czyta pliki bez BOM jako ANSI.
# =============================================================================
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'

$isAdm = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
  [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdm) {
  Write-Host 'Reset kolejki drukarki wymaga uprawnien administratora - potwierdz w oknie UAC.' -ForegroundColor Yellow
  try {
    Start-Process -FilePath powershell.exe -Verb RunAs -ErrorAction Stop -ArgumentList @(
      '-NoProfile', '-ExecutionPolicy', 'Bypass', '-NoExit', '-File', ('"{0}"' -f $PSCommandPath))
    Write-Host 'Reset dziala w nowym oknie (administrator). To okno mozna zamknac.' -ForegroundColor Green
  } catch {
    Write-Host 'BLAD: brak zgody na uprawnienia administratora - reset przerwany.' -ForegroundColor Red
    Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue
  }
  return
}

try { $Host.UI.RawUI.WindowTitle = 'Reset kolejki drukarki' } catch {}
Write-Host '== Reset kolejki drukarki ==' -ForegroundColor White

$script:bledy = 0
$spool = Join-Path $env:SystemRoot 'System32\spool\PRINTERS'
$stany = @{ 0 = 'gotowa'; 1 = 'wstrzymana'; 2 = 'blad'; 3 = 'usuwanie'; 4 = 'zaciecie papieru'; 5 = 'brak papieru'
  6 = 'reczne podawanie'; 7 = 'problem z papierem'; 8 = 'offline'; 9 = 'we/wy aktywne'; 10 = 'zajeta'; 11 = 'drukuje'
  12 = 'pelny odbiornik'; 13 = 'niedostepna'; 14 = 'oczekuje'; 15 = 'przetwarza'; 16 = 'inicjalizacja'; 17 = 'rozgrzewanie'
  18 = 'malo tonera'; 19 = 'brak tonera'; 20 = 'blad strony'; 21 = 'wymaga uwagi'; 22 = 'brak pamieci'; 23 = 'otwarta pokrywa'
  24 = 'nieznany blad'; 25 = 'oszczedzanie energii' }

function Krok([string]$Nazwa, [scriptblock]$Blok) {
  Write-Host ''
  Write-Host "-> $Nazwa" -ForegroundColor Cyan
  try { & $Blok } catch {
    Write-Host "BLAD: $Nazwa - $($_.Exception.Message)" -ForegroundColor Red
    $script:bledy++
  }
}
function Pytaj([string]$Tekst) {
  try { while ([Console]::KeyAvailable) { [void][Console]::ReadKey($true) } } catch {}
  (Read-Host $Tekst) -match '^[tTyY]'
}
function Show-Drukarki {
  $dr = @(Get-Printer -ErrorAction Stop | Sort-Object Name)
  if (-not $dr.Count) { Write-Host '   brak drukarek'; return }
  $dom = (Get-CimInstance Win32_Printer -Filter 'Default=TRUE' -ErrorAction SilentlyContinue).Name
  foreach ($d in $dr) {
    $z = @(Get-PrintJob -PrinterName $d.Name -ErrorAction SilentlyContinue).Count
    $st = $stany[[int]$d.PrinterStatus]; if (-not $st) { $st = "$($d.PrinterStatus)" }
    $k = if ($st -eq 'gotowa' -or $st -eq 'oszczedzanie energii') { 'Gray' } else { 'Yellow' }
    $txt = '   {0}{1} - {2}, zadan w kolejce: {3}' -f $d.Name, $(if ($d.Name -eq $dom) { ' (domyslna)' } else { '' }), $st, $z
    Write-Host $txt -ForegroundColor $k
  }
}

# ------------------------------------------------------------ STAN ---
$svc = Get-Service -Name Spooler -ErrorAction SilentlyContinue
if (-not $svc) { Write-Host 'BLAD: brak uslugi Bufor wydruku (Spooler) w systemie.' -ForegroundColor Red; Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue; return }
if ($svc.StartType -eq 'Disabled') {
  Write-Host ''
  Write-Host 'Usluga Bufor wydruku jest WYLACZONA - bez niej nie da sie drukowac.' -ForegroundColor Yellow
  Write-Host '(Bywa wylaczana celowo na komputerach bez drukarki, np. po luce PrintNightmare.)' -ForegroundColor DarkGray
  if (-not (Pytaj 'Wlaczyc ja (uruchamianie automatyczne)? [t/N]')) {
    Write-Host 'Bez uslugi reset nie ma sensu - koncze.' -ForegroundColor Yellow
    Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue
    return
  }
  Set-Service -Name Spooler -StartupType Automatic
}

if ($svc.Status -eq 'Running') { Krok 'Drukarki przed resetem' { Show-Drukarki } }

# ------------------------------------------------------------ RESET ---
Krok 'Zatrzymywanie bufora wydruku' {
  Stop-Service -Name Spooler -Force -ErrorAction Stop
  # Sterowniki drukarek potrafia trzymac pliki jeszcze chwile po zatrzymaniu uslugi
  Get-Process -Name PrintIsolationHost, splwow64 -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  Start-Sleep -Seconds 1
  Write-Host '   zatrzymany'
}

Krok 'Usuwanie zadan z kolejki' {
  $f = @(Get-ChildItem -LiteralPath $spool -File -Force -ErrorAction SilentlyContinue)
  if (-not $f.Count) { Write-Host '   kolejka byla pusta'; return }
  $f | Remove-Item -Force -ErrorAction SilentlyContinue
  $zost = @(Get-ChildItem -LiteralPath $spool -File -Force -ErrorAction SilentlyContinue).Count
  Write-Host "   usunieto plikow: $($f.Count - $zost)"
  if ($zost) { Write-Host "   nie udalo sie usunac: $zost (uruchom ponownie komputer)" -ForegroundColor Yellow }
}

Krok 'Uruchamianie bufora wydruku' {
  Start-Service -Name Spooler -ErrorAction Stop
  Start-Sleep -Seconds 2
  Write-Host '   dziala'
}

Krok 'Drukarki po resecie' { Show-Drukarki }

# ------------------------------------------------- STRONA TESTOWA ---
$dom = Get-CimInstance Win32_Printer -Filter 'Default=TRUE' -ErrorAction SilentlyContinue
if ($dom -and (Get-Service -Name Spooler).Status -eq 'Running') {
  Write-Host ''
  if (Pytaj "Wydrukowac strone testowa na drukarce domyslnej ($($dom.Name))? [t/N]") {
    Krok 'Strona testowa' {
      $r = Invoke-CimMethod -InputObject $dom -MethodName PrintTestPage -ErrorAction Stop
      if ($r.ReturnValue -ne 0) { throw "kod $($r.ReturnValue)" }
      Write-Host '   wyslana do drukarki'
    }
  }
}

Write-Host ''
if ($script:bledy -eq 0) { Write-Host '== Gotowe: kolejka drukarki wyczyszczona ==' -ForegroundColor Green }
else { Write-Host "== Zakonczono z bledami: $($script:bledy) ==" -ForegroundColor Red }
Write-Host 'Drukarka offline: sprawdz zasilanie, kabel albo Wi-Fi drukarki; czasem pomaga jej wylaczenie na 30 s.' -ForegroundColor DarkGray

Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue
