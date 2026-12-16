# =============================================================================
#  win_avscan.ps1 - skan antywirusowy Microsoft Defender:
#    stan ochrony, aktualizacja sygnatur, skan szybki / pelny / offline
#    (do wyboru), lista wykrytych zagrozen; usuwanie pozostalych zagrozen
#    tylko po potwierdzeniu.
#  Wymaga uprawnien administratora - sam prosi o nie oknem UAC.
#  Po zakonczeniu usuwa swoj plik; jesli trzeba, proponuje restart.
#  Tylko znaki ASCII: Windows PowerShell 5.1 czyta pliki bez BOM jako ANSI.
# =============================================================================
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'

$isAdm = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
  [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdm) {
  Write-Host 'Skan antywirusowy wymaga uprawnien administratora - potwierdz w oknie UAC.' -ForegroundColor Yellow
  try {
    Start-Process -FilePath powershell.exe -Verb RunAs -ErrorAction Stop -ArgumentList @(
      '-NoProfile', '-ExecutionPolicy', 'Bypass', '-NoExit', '-File', ('"{0}"' -f $PSCommandPath))
    Write-Host 'Skan dziala w nowym oknie (administrator). To okno mozna zamknac.' -ForegroundColor Green
  } catch {
    Write-Host 'BLAD: brak zgody na uprawnienia administratora - skan przerwany.' -ForegroundColor Red
    Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue
  }
  return
}

try { $Host.UI.RawUI.WindowTitle = 'Skan antywirusowy' } catch {}
$osn = (Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue).Caption
Write-Host "== Skan antywirusowy: $osn ==" -ForegroundColor White

$script:bledy = 0
$script:restart = $false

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
  Read-Host $Tekst
}
function Zakoncz {
  Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue
}
$wagi = @{ 0 = 'nieznane'; 1 = 'niskie'; 2 = 'srednie'; 4 = 'wysokie'; 5 = 'powazne' }
$stany = @{ 1 = 'wykryte'; 2 = 'wyczyszczone'; 3 = 'w kwarantannie'; 4 = 'usuniete'; 5 = 'dozwolone'; 6 = 'zablokowane'
  102 = 'kwarantanna nieudana'; 103 = 'usuwanie nieudane'; 104 = 'zezwolenie nieudane'; 105 = 'porzucone'; 107 = 'blokada nieudana' }
# Wykrycia od $Od z nazwa i waga zagrozenia
function Get-Wykrycia([datetime]$Od) {
  $thr = @{}
  foreach ($t in @(Get-MpThreat -ErrorAction SilentlyContinue)) { $thr[[string]$t.ThreatID] = $t }
  @(Get-MpThreatDetection -ErrorAction SilentlyContinue | Where-Object { $_.InitialDetectionTime -ge $Od } |
      Sort-Object InitialDetectionTime -Descending | ForEach-Object {
        $t = $thr[[string]$_.ThreatID]
        [pscustomobject]@{
          Nazwa  = if ($t) { $t.ThreatName } else { "ID $($_.ThreatID)" }
          Waga   = if ($t) { $wagi[[int]$t.SeverityID] } else { '' }
          Stan   = $stany[[int]$_.ThreatStatusID]
          Aktywne = [bool]($t -and $t.IsActive)
          Plik   = (@($_.Resources) | Select-Object -First 1) -replace '^[a-z]+:_', ''
          Kiedy  = $_.InitialDetectionTime
        }
      })
}
function Show-Wykrycia($Lista) {
  foreach ($w in $Lista) {
    $k = if ($w.Aktywne) { 'Red' } else { 'Yellow' }
    Write-Host ('   {0:yyyy-MM-dd HH:mm}  {1} ({2}) - {3}' -f $w.Kiedy, $w.Nazwa, $w.Waga, $w.Stan) -ForegroundColor $k
    if ($w.Plik) { Write-Host "      $($w.Plik)" -ForegroundColor DarkGray }
  }
}

# ------------------------------------------------------------ STAN ---
$mp = $null
try { $mp = Get-MpComputerStatus -ErrorAction Stop } catch {}
$inne = @(Get-CimInstance -Namespace root/SecurityCenter2 -ClassName AntiVirusProduct -ErrorAction SilentlyContinue |
    Where-Object { $_.displayName -notmatch 'Defender' } | ForEach-Object { $_.displayName })

if (-not $mp -or -not $mp.AntivirusEnabled -or $mp.AMRunningMode -eq 'Not running') {
  Write-Host ''
  Write-Host 'Microsoft Defender nie dziala na tym komputerze.' -ForegroundColor Yellow
  if ($inne.Count) { Write-Host "Zainstalowany antywirus: $($inne -join ', ') - wykonaj skan w nim." -ForegroundColor Yellow }
  Zakoncz
  return
}

Krok 'Stan ochrony' {
  $tryb = "$($mp.AMRunningMode)"
  if ($tryb) { Write-Host "   tryb pracy:                $tryb" }
  if ($tryb -and $tryb -ne 'Normal') {
    Write-Host "   ! Defender jest w trybie pasywnym$(if ($inne.Count) { " (glowny antywirus: $($inne -join ', '))" })" -ForegroundColor Yellow
    Write-Host '     skan zadziala, ale zagrozenia usuwa glowny antywirus' -ForegroundColor Yellow
  }
  $rt = if ($mp.RealTimeProtectionEnabled) { 'wlaczona' } else { 'WYLACZONA' }
  Write-Host "   ochrona w czasie rzecz.:   $rt" -ForegroundColor $(if ($mp.RealTimeProtectionEnabled) { 'Gray' } else { 'Red' })
  if ($null -ne $mp.IsTamperProtected) {
    Write-Host "   ochrona przed naruszeniem: $(if ($mp.IsTamperProtected) { 'wlaczona' } else { 'wylaczona' })"
  }
  Write-Host "   wiek sygnatur:             $($mp.AntivirusSignatureAge) dni (wersja $($mp.AntivirusSignatureVersion))"
  $q = if ($mp.QuickScanAge -lt 4000) { "$($mp.QuickScanAge) dni temu" } else { 'nigdy' }
  $f = if ($mp.FullScanAge -lt 4000) { "$($mp.FullScanAge) dni temu" } else { 'nigdy' }
  Write-Host "   ostatni skan szybki:       $q"
  Write-Host "   ostatni skan pelny:        $f"
  $hist = @(Get-Wykrycia (Get-Date).AddDays(-30))
  if ($hist.Count) {
    Write-Host "   wykrycia z ostatnich 30 dni: $($hist.Count)" -ForegroundColor Yellow
    Show-Wykrycia ($hist | Select-Object -First 5)
  } else { Write-Host '   brak wykryc w ostatnich 30 dniach' }
}

Krok 'Aktualizacja sygnatur' {
  try { Update-MpSignature -ErrorAction Stop; Write-Host '   sygnatury aktualne' }
  catch {
    $cmd = Join-Path $env:ProgramFiles 'Windows Defender\MpCmdRun.exe'
    & $cmd -SignatureUpdate | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "nie udalo sie zaktualizowac (brak internetu?) - skan uzyje sygnatur sprzed $($mp.AntivirusSignatureAge) dni" }
    Write-Host '   sygnatury aktualne'
  }
}

# ----------------------------------------------------------- WYBOR ---
Write-Host ''
Write-Host 'Rodzaj skanu:' -ForegroundColor White
Write-Host '  1 - szybki: miejsca, w ktorych najczesciej siedzi zlosliwe oprogramowanie (kilka minut)'
Write-Host '  2 - pelny: wszystkie pliki i dyski (zwykle od 30 minut do kilku godzin)'
Write-Host '  3 - offline: Microsoft Defender Offline - RESTART komputera i skan przed startem Windows (ok. 15 minut)'
Write-Host '  0 - bez skanu'
$wyb = (Pytaj 'Wybierz [1]').Trim()
if (-not $wyb) { $wyb = '1' }

if ($wyb -eq '3') {
  if ((Pytaj 'Komputer uruchomi sie ponownie za chwile. Zapisz otwarte pliki. Kontynuowac? [t/N]') -match '^[tTyY]') {
    Zakoncz
    try {
      Start-MpWDOScan -ErrorAction Stop
      Write-Host 'Skan offline zaplanowany - komputer zaraz sie zrestartuje. Wynik: Zabezpieczenia Windows > Historia ochrony.' -ForegroundColor Green
    } catch { Write-Host "BLAD: skan offline - $($_.Exception.Message)" -ForegroundColor Red }
    return
  }
  $wyb = '0'
}

$start = (Get-Date).AddSeconds(-5)
if ($wyb -in '1', '2') {
  $typ = if ($wyb -eq '2') { 'FullScan' } else { 'QuickScan' }
  # Nie usypiaj komputera w trakcie skanu (ES_CONTINUOUS | ES_SYSTEM_REQUIRED)
  try {
    Add-Type -Namespace WinAv -Name Power -ErrorAction Stop -MemberDefinition `
      '[DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint esFlags);'
    [void][WinAv.Power]::SetThreadExecutionState([uint32]2147483649)
  } catch {}
  Krok $(if ($typ -eq 'FullScan') { 'Skan pelny' } else { 'Skan szybki' }) {
    $t0 = Get-Date
    try { $job = Start-MpScan -ScanType $typ -AsJob -ErrorAction Stop }
    catch [System.Management.Automation.ParameterBindingException] {
      # Starsze wersje modulu bez -AsJob: skan bez licznika czasu
      Write-Host '   trwa skan (bez licznika czasu)...'
      Start-MpScan -ScanType $typ -ErrorAction Stop
      Write-Host ('   skan zakonczony ({0:h\:mm\:ss})' -f ((Get-Date) - $t0))
      return
    }
    while ($job.State -in 'NotStarted', 'Running') {
      Write-Host ("`r   trwa skan... {0:h\:mm\:ss}  " -f ((Get-Date) - $t0)) -NoNewline
      Start-Sleep -Seconds 5
    }
    Write-Host ''
    $st = $job.State
    $err = @($job.ChildJobs | ForEach-Object { $_.Error } | ForEach-Object { "$_" }) -join '; '
    Remove-Job $job -Force -ErrorAction SilentlyContinue
    if ($st -ne 'Completed') { throw "skan zakonczony ze stanem $st $err" }
    Write-Host ('   skan zakonczony ({0:h\:mm\:ss})' -f ((Get-Date) - $t0))
  }
  try { [void][WinAv.Power]::SetThreadExecutionState([uint32]2147483648) } catch {}
}

# ----------------------------------------------------------- WYNIK ---
$nowe = @()
if ($wyb -in '1', '2') {
  Krok 'Wynik skanu' {
    $script:nowe = @(Get-Wykrycia $start)
    if (-not $script:nowe.Count) { Write-Host '   Nie wykryto zagrozen' -ForegroundColor Green; return }
    Write-Host "   Wykryte zagrozenia: $($script:nowe.Count)" -ForegroundColor Red
    Show-Wykrycia $script:nowe
  }
}

$akt = @(Get-MpThreat -ErrorAction SilentlyContinue | Where-Object { $_.IsActive })
if ($akt.Count) {
  Write-Host ''
  Write-Host "Aktywne zagrozenia, ktorych Defender nie usunal: $(($akt | ForEach-Object { $_.ThreatName }) -join ', ')" -ForegroundColor Red
  if ((Pytaj 'Usunac je teraz (domyslna akcja Defendera: kwarantanna lub usuniecie)? [t/N]') -match '^[tTyY]') {
    Krok 'Usuwanie zagrozen' {
      Remove-MpThreat -ErrorAction Stop
      $zost = @(Get-MpThreat -ErrorAction SilentlyContinue | Where-Object { $_.IsActive })
      if ($zost.Count) { throw "nadal aktywne: $(($zost | ForEach-Object { $_.ThreatName }) -join ', ')" }
      Write-Host '   usuniete' -ForegroundColor Green
    }
  }
}

# ---------------------------------------------------------- RAPORT ---
$mp2 = Get-MpComputerStatus -ErrorAction SilentlyContinue
Write-Host ''
if ($mp2.FullScanRequired) { Write-Host 'UWAGA: Defender zaleca skan pelny - uruchom skrypt ponownie i wybierz 2' -ForegroundColor Yellow }
if ($mp2.RebootRequired) { $script:restart = $true; Write-Host 'UWAGA: Defender potrzebuje restartu, zeby dokonczyc usuwanie' -ForegroundColor Yellow }
$aktPo = @(Get-MpThreat -ErrorAction SilentlyContinue | Where-Object { $_.IsActive })
if ($aktPo.Count) {
  Write-Host '== Zostaly aktywne zagrozenia - sprawdz Zabezpieczenia Windows > Ochrona przed wirusami i zagrozeniami ==' -ForegroundColor Red
  Write-Host 'Mozesz tez uruchomic skrypt ponownie i wybrac skan offline (3).' -ForegroundColor DarkGray
} elseif ($script:bledy) { Write-Host "== Zakonczono z bledami: $($script:bledy) ==" -ForegroundColor Red }
elseif ($nowe.Count) { Write-Host '== Gotowe: zagrozenia unieszkodliwione ==' -ForegroundColor Yellow }
elseif ($wyb -in '1', '2') { Write-Host '== Gotowe: nie wykryto zagrozen ==' -ForegroundColor Green }
else { Write-Host '== Gotowe (bez skanu) ==' -ForegroundColor Green }

Zakoncz

if ($script:restart -and ((Pytaj 'Uruchomic ponownie teraz? [t/N]') -match '^[tTyY]')) {
  & shutdown.exe /r /t 30 /c 'Restart po skanie antywirusowym (anuluj: shutdown /a)'
  Write-Host 'Restart za 30 s. Zapisz otwarte pliki. Anulowanie: shutdown /a'
}
