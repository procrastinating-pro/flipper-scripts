# =============================================================================
#  win_bluetooth.ps1 - reset Bluetooth Windows:
#    adapter i sparowane urzadzenia, uslugi Bluetooth (wlaczenie wylaczonych,
#    restart); wylaczenie i wlaczenie adaptera oraz usuniecie sparowanego
#    urzadzenia tylko po potwierdzeniu.
#  Wymaga uprawnien administratora - sam prosi o nie oknem UAC.
#  Po zakonczeniu usuwa swoj plik.
#  Tylko znaki ASCII: Windows PowerShell 5.1 czyta pliki bez BOM jako ANSI.
# =============================================================================
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'

$isAdm = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
  [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdm) {
  Write-Host 'Reset Bluetooth wymaga uprawnien administratora - potwierdz w oknie UAC.' -ForegroundColor Yellow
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

try { $Host.UI.RawUI.WindowTitle = 'Reset Bluetooth' } catch {}
Write-Host '== Reset Bluetooth ==' -ForegroundColor White
$script:bledy = 0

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
# Adaptery: urzadzenia klasy Bluetooth podlaczone przez USB/PCI (nie profile urzadzen)
function Get-Adaptery {
  @(Get-PnpDevice -Class Bluetooth -PresentOnly -ErrorAction SilentlyContinue | Where-Object { $_.InstanceId -match '^(USB|PCI|ACPI|UART|SDIO)\\' })
}
# Sparowane urzadzenia: BTHENUM\DEV_<adres> (klasyczne) i BTHLE\DEV_<adres> (Low Energy)
function Get-Sparowane {
  @(Get-PnpDevice -Class Bluetooth -ErrorAction SilentlyContinue | Where-Object { $_.InstanceId -match '^(BTHENUM|BTHLE)\\DEV_([0-9A-F]{12})' } |
      ForEach-Object {
        [void]($_.InstanceId -match 'DEV_([0-9A-F]{12})')
        [pscustomobject]@{ Nazwa = $_.FriendlyName; Adres = $Matches[1]; Obecne = $_.Present; Stan = $_.Status; Id = $_.InstanceId }
      } | Sort-Object Adres -Unique)
}

Krok 'Adapter Bluetooth' {
  $a = Get-Adaptery
  if (-not $a.Count) {
    Write-Host '   nie znaleziono adaptera Bluetooth (wylaczony w BIOS/UEFI, tryb samolotowy albo brak sterownika)' -ForegroundColor Yellow
  }
  foreach ($d in $a) {
    $k = if ($d.Status -eq 'OK') { 'Gray' } else { 'Yellow' }
    Write-Host ('   [{0,-7}] {1}' -f $d.Status, $d.FriendlyName) -ForegroundColor $k
  }
}

Krok 'Uslugi Bluetooth' {
  $sv = @(Get-Service -Name bthserv, BTAGService, BthAvctpSvc, 'BluetoothUserService_*' -ErrorAction SilentlyContinue)
  foreach ($s in $sv) {
    if ($s.StartType -eq 'Disabled' -and $s.Name -notlike 'BluetoothUserService_*') {
      Write-Host "   ! $($s.Name) ($($s.DisplayName)) byla wylaczona - wlaczam (Reczny)" -ForegroundColor Yellow
      Set-Service -Name $s.Name -StartupType Manual
    }
  }
  foreach ($s in $sv) {
    try { Restart-Service -Name $s.Name -Force -ErrorAction Stop; Write-Host "   $($s.Name): zrestartowana" }
    catch { try { Start-Service -Name $s.Name -ErrorAction Stop; Write-Host "   $($s.Name): uruchomiona" } catch { Write-Host "   $($s.Name): nie dziala ($($_.Exception.Message))" -ForegroundColor Yellow } }
  }
}

$a = Get-Adaptery
$zle = @($a | Where-Object { $_.Status -ne 'OK' })
Write-Host ''
$pyt = if ($zle.Count) { "Adapter zglasza problem. Wylaczyc go i wlaczyc ponownie? [t/N]" } else { 'Wylaczyc adapter i wlaczyc ponownie (pomaga, gdy urzadzenia nie chca sie laczyc)? [t/N]' }
if ($a.Count -and (Pytaj $pyt)) {
  Krok 'Ponowne wlaczenie adaptera' {
    foreach ($d in $a) {
      Disable-PnpDevice -InstanceId $d.InstanceId -Confirm:$false -ErrorAction SilentlyContinue
      Start-Sleep -Seconds 3
      Enable-PnpDevice -InstanceId $d.InstanceId -Confirm:$false -ErrorAction Stop
      Write-Host "   $($d.FriendlyName): wlaczony ponownie"
    }
    Start-Sleep -Seconds 3
  }
}

Krok 'Sparowane urzadzenia' {
  $script:sp = Get-Sparowane
  if (-not $script:sp.Count) { Write-Host '   brak'; return }
  $i = 0
  foreach ($d in $script:sp) {
    $i++
    $adr = ($d.Adres -split '(..)' | Where-Object { $_ }) -join ':'
    Write-Host ('   {0}) {1}  {2}{3}' -f $i, $adr, $d.Nazwa, $(if (-not $d.Obecne) { '  (niepolaczone)' } elseif ($d.Stan -ne 'OK') { "  ($($d.Stan))" } else { '' }))
  }
}

if ($script:sp.Count) {
  Write-Host ''
  Write-Host 'Urzadzenie, ktore nie chce sie polaczyc, czesto pomaga usunac i sparowac od nowa.'
  try { while ([Console]::KeyAvailable) { [void][Console]::ReadKey($true) } } catch {}
  $nr = Read-Host 'Numer urzadzenia do usuniecia (Enter = zadne)'
  if ($nr -match '^\d+$' -and [int]$nr -ge 1 -and [int]$nr -le $script:sp.Count) {
    $d = $script:sp[[int]$nr - 1]
    if (Pytaj "   Usunac $($d.Nazwa)? [t/N]") {
      Krok 'Usuwanie urzadzenia' {
        Add-Type -Namespace WinBt -Name Api -ErrorAction SilentlyContinue -MemberDefinition `
          '[DllImport("BluetoothAPIs.dll")] public static extern uint BluetoothRemoveDevice(ref ulong address);'
        $adr = [Convert]::ToUInt64($d.Adres, 16)
        $r = [WinBt.Api]::BluetoothRemoveDevice([ref]$adr)
        if ($r -ne 0) { throw "BluetoothRemoveDevice: kod $r" }
        Write-Host '   usuniete - wlacz parowanie na urzadzeniu i dodaj je: Ustawienia > Bluetooth > Dodaj urzadzenie'
      }
    }
  }
}

Write-Host ''
if ($script:bledy -eq 0) { Write-Host '== Gotowe: Bluetooth zrestartowany ==' -ForegroundColor Green }
else { Write-Host "== Zakonczono z bledami: $($script:bledy) ==" -ForegroundColor Red }
Write-Host 'Sprawdz tez tryb samolotowy i przelacznik Bluetooth w Centrum akcji (Win+A).' -ForegroundColor DarkGray
Write-Host 'Sluchawki polaczone, ale bez dzwieku: reset-dzwieku-windows.txt.' -ForegroundColor DarkGray

Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue
