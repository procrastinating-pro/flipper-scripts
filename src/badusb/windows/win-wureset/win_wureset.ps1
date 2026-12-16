# =============================================================================
#  win_wureset.ps1 - reset skladnikow Windows Update:
#    diagnoza (ostatnie bledy aktualizacji, uslugi, zasady WSUS, proxy),
#    zatrzymanie uslug, SoftwareDistribution i catroot2 -> *.old, kolejka BITS,
#    ponowne uruchomienie uslug, test wyszukiwania aktualizacji.
#  Niczego nie instaluje - do tego sluzy aktualizacja-windows.txt.
#  Wymaga uprawnien administratora - sam prosi o nie oknem UAC.
#  Po zakonczeniu usuwa swoj plik.
#  Tylko znaki ASCII: Windows PowerShell 5.1 czyta pliki bez BOM jako ANSI.
# =============================================================================
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'

$isAdm = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
  [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdm) {
  Write-Host 'Reset Windows Update wymaga uprawnien administratora - potwierdz w oknie UAC.' -ForegroundColor Yellow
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

try { $Host.UI.RawUI.WindowTitle = 'Reset Windows Update' } catch {}
$cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue
$osn = (Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue).Caption
Write-Host ("== Reset Windows Update: {0} {1} (build {2}.{3}) ==" -f $osn, $cv.DisplayVersion, $cv.CurrentBuild, $cv.UBR)

$script:bledy = 0
$sd = Join-Path $env:SystemRoot 'SoftwareDistribution'
$cr = Join-Path $env:SystemRoot 'System32\catroot2'
$bitsDir = Join-Path $env:ProgramData 'Microsoft\Network\Downloader'
# Kolejnosc zatrzymywania; uruchamianie w odwrotnej
$uslugi = @('UsoSvc', 'wuauserv', 'bits', 'msiserver', 'cryptsvc')
# Domyslny typ uruchamiania, ustawiany tylko gdy usluga jest wylaczona (Disabled)
$domyslne = @{ wuauserv = 'Manual'; bits = 'Manual'; cryptsvc = 'Automatic'; msiserver = 'Manual'; UsoSvc = 'Automatic' }

function Krok([string]$Nazwa, [scriptblock]$Blok) {
  Write-Host ''
  Write-Host "-> $Nazwa" -ForegroundColor Cyan
  try { $null = & $Blok; $true } catch {
    Write-Host "BLAD: $Nazwa - $($_.Exception.Message)" -ForegroundColor Red
    $script:bledy++
    $false
  }
}
function Pytaj([string]$Tekst) {
  try { while ([Console]::KeyAvailable) { [void][Console]::ReadKey($true) } } catch {}
  (Read-Host $Tekst) -match '^[tTyY]'
}
function Test-RebootPending {
  (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') -or
  (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending')
}
function Get-Usluga([string]$Nazwa) { Get-Service -Name $Nazwa -ErrorAction SilentlyContinue }
function Stop-Uslugi {
  foreach ($i in 1..3) {
    foreach ($n in $uslugi) {
      $s = Get-Usluga $n
      if ($s -and $s.Status -ne 'Stopped') { Stop-Service -Name $n -Force -ErrorAction SilentlyContinue }
    }
    $dziala = @($uslugi | Where-Object { $s = Get-Usluga $_; $s -and $s.Status -ne 'Stopped' })
    if (-not $dziala.Count) { return }
    Start-Sleep -Seconds 3
  }
  throw "nie udalo sie zatrzymac: $($dziala -join ', ')"
}
function Start-Uslugi {
  foreach ($n in 'cryptsvc', 'bits', 'wuauserv', 'UsoSvc') {
    if (-not (Get-Usluga $n)) { continue }
    try { Start-Service -Name $n -ErrorAction Stop; Write-Host "   $n uruchomiona" }
    catch { Write-Host "   $n - nie udalo sie uruchomic: $($_.Exception.Message)" -ForegroundColor Red; $script:bledy++ }
  }
}
# Zmiana nazwy na *.old (poprzedni *.old jest usuwany); kilka prob, bo uslugi lubia wstawac same
function Rename-Old([string]$Path) {
  if (-not (Test-Path -LiteralPath $Path)) { Write-Host "   $Path - brak, pomijam"; return }
  $old = "$Path.old"
  if (Test-Path -LiteralPath $old) {
    Remove-Item -LiteralPath $old -Recurse -Force -ErrorAction SilentlyContinue
    if (Test-Path -LiteralPath $old) { $old = '{0}.old-{1:yyyyMMdd-HHmmss}' -f $Path, (Get-Date) }
  }
  foreach ($i in 1..3) {
    try { Rename-Item -LiteralPath $Path -NewName (Split-Path $old -Leaf) -ErrorAction Stop; Write-Host "   $Path -> $(Split-Path $old -Leaf)"; return }
    catch { $err = $_.Exception.Message; Stop-Uslugi; Start-Sleep -Seconds 2 }
  }
  throw "nie udalo sie zmienic nazwy $Path - $err"
}

# --------------------------------------------------------- DIAGNOZA ---
Krok 'Ostatnie nieudane aktualizacje' {
  $srch = (New-Object -ComObject Microsoft.Update.Session).CreateUpdateSearcher()
  $n = $srch.GetTotalHistoryCount()
  $hist = if ($n) { @($srch.QueryHistory(0, [math]::Min($n, 100))) } else { @() }
  $zle = @($hist | Where-Object { $_.ResultCode -in 4, 5 -and $_.Date -gt (Get-Date).AddDays(-60) } | Select-Object -First 5)
  if (-not $zle.Count) { Write-Host '   brak nieudanych aktualizacji w ostatnich 60 dniach'; return }
  foreach ($u in $zle) {
    Write-Host ('   {0:yyyy-MM-dd}  0x{1:X8}  {2}' -f $u.Date.ToLocalTime(), $u.HResult, $u.Title) -ForegroundColor Yellow
  }
} | Out-Null

Krok 'Uslugi' {
  foreach ($n in $uslugi) {
    $s = Get-Usluga $n
    if (-not $s) { continue }
    Write-Host ('   {0,-10} {1,-8} {2}' -f $n, $s.Status, $s.StartType)
    if ($s.StartType -eq 'Disabled') {
      Write-Host "   ! $n jest wylaczona - przywracam typ uruchamiania $($domyslne[$n])" -ForegroundColor Yellow
      Set-Service -Name $n -StartupType $domyslne[$n] -ErrorAction Stop
    }
  }
  $pol = Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate' -ErrorAction SilentlyContinue
  if ($pol.WUServer) { Write-Host "   INFO: aktualizacje z serwera WSUS: $($pol.WUServer) (komputer firmowy? reset moze nie pomoc)" -ForegroundColor Yellow }
  if ($pol.DisableWindowsUpdateAccess -eq 1) { Write-Host '   INFO: zasada DisableWindowsUpdateAccess blokuje Windows Update' -ForegroundColor Yellow }
  $au = Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate\AU' -ErrorAction SilentlyContinue
  if ($au.NoAutoUpdate -eq 1) { Write-Host '   INFO: zasada NoAutoUpdate wylacza automatyczne aktualizacje' -ForegroundColor Yellow }
  $px = (& netsh.exe winhttp show proxy) -join ' '
  if ($px -match '(\S+:\d+)') { Write-Host "   INFO: systemowe proxy WinHTTP: $($Matches[1]) (netsh winhttp show proxy)" -ForegroundColor Yellow }
} | Out-Null

if (Test-RebootPending) {
  Write-Host ''
  Write-Host 'UWAGA: system czeka na restart po aktualizacjach. Reset teraz moze przerwac ich instalacje.' -ForegroundColor Yellow
  if (Pytaj 'Uruchomic ponownie teraz (potem uruchom skrypt jeszcze raz, jesli problem zostanie)? [t/N]') {
    Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue
    & shutdown.exe /r /t 30 /c 'Restart przed resetem Windows Update (anuluj: shutdown /a)'
    Write-Host 'Restart za 30 s. Zapisz otwarte pliki. Anulowanie: shutdown /a'
    return
  }
}
if (Get-Process -Name TiWorker, TrustedInstaller -ErrorAction SilentlyContinue) {
  Write-Host ''
  Write-Host 'UWAGA: trwa instalacja aktualizacji albo skladnikow systemu (TiWorker / TrustedInstaller).' -ForegroundColor Yellow
  if (-not (Pytaj 'Przerwac ja i kontynuowac reset (tylko jesli instalacja wyraznie sie zawiesila)? [t/N]')) {
    Write-Host 'Reset przerwany - poczekaj, az instalacja sie skonczy.' -ForegroundColor Yellow
    Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue
    return
  }
}

# ------------------------------------------------------------ RESET ---
$zatrz = Krok 'Zatrzymywanie uslug Windows Update' { Stop-Uslugi; Write-Host "   zatrzymane: $($uslugi -join ', ')" }

if ($zatrz) {
  Krok 'SoftwareDistribution (pobrane aktualizacje i baza Windows Update)' { Rename-Old $sd } | Out-Null
  Krok 'catroot2 (baza podpisow aktualizacji)' { Rename-Old $cr } | Out-Null
  Krok 'Kolejka pobierania BITS' {
    $f = @(Get-ChildItem -LiteralPath $bitsDir -File -Force -ErrorAction SilentlyContinue)
    if (-not $f.Count) { Write-Host '   pusta'; return }
    $f | Remove-Item -Force -ErrorAction SilentlyContinue
    $zost = @($f | Where-Object { Test-Path -LiteralPath $_.FullName }).Count
    Write-Host "   usunieto plikow: $($f.Count - $zost)"
    if ($zost) { Write-Host "   pominieto uzywanych: $zost" -ForegroundColor Yellow }
  } | Out-Null
}

Krok 'Uruchamianie uslug' { Start-Uslugi } | Out-Null

# ------------------------------------------------------------- TEST ---
$ok = Krok 'Test: wyszukiwanie aktualizacji (moze potrwac kilka minut)' {
  $s = New-Object -ComObject Microsoft.Update.Session
  $s.ClientApplicationID = 'win_wureset.ps1'
  $r = $s.CreateUpdateSearcher().Search('IsInstalled=0 and IsHidden=0')
  Write-Host "   Windows Update dziala - dostepnych aktualizacji: $($r.Updates.Count)" -ForegroundColor Green
  foreach ($u in @($r.Updates | Select-Object -First 8)) { Write-Host "    - $($u.Title)" }
  try { & (Join-Path $env:SystemRoot 'System32\UsoClient.exe') StartScan 2>$null } catch {}
}

# ----------------------------------------------------------- RAPORT ---
Write-Host ''
$stare = @("$sd.old", "$cr.old") | Where-Object { Test-Path -LiteralPath $_ }
if ($stare) {
  Write-Host 'Stare foldery mozna usunac, gdy aktualizacje beda dzialac (zostana tez usuniete przy nastepnym resecie):' -ForegroundColor DarkGray
  foreach ($p in $stare) { Write-Host "  $p" -ForegroundColor DarkGray }
  Write-Host 'Historia aktualizacji w Ustawieniach bedzie teraz pusta - to normalne.' -ForegroundColor DarkGray
}
if ($ok -and $script:bledy -eq 0) {
  Write-Host '== Gotowe: Windows Update zresetowany ==' -ForegroundColor Green
  Write-Host 'Zainstaluj aktualizacje w Ustawieniach albo skryptem aktualizacja-windows.txt.'
} else {
  Write-Host "== Zakonczono z bledami: $($script:bledy) ==" -ForegroundColor Red
  Write-Host 'Jesli bledy zostana po restarcie, uruchom naprawa-windows.txt (DISM + SFC), a gdy problem dotyczy' -ForegroundColor DarkGray
  Write-Host 'polaczenia - reset-sieci-windows.txt.' -ForegroundColor DarkGray
}

Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue
