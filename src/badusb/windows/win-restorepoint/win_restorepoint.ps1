# =============================================================================
#  win_restorepoint.ps1 - punkt przywracania systemu Windows:
#    stan ochrony systemu na dysku systemowym, wlaczenie jej po potwierdzeniu,
#    utworzenie punktu przywracania (takze gdy w ciagu 24 h byl juz inny),
#    sprawdzenie, ze powstal, i lista ostatnich punktow.
#  Wymaga uprawnien administratora - sam prosi o nie oknem UAC.
#  Po zakonczeniu usuwa swoj plik.
#  Tylko znaki ASCII: Windows PowerShell 5.1 czyta pliki bez BOM jako ANSI.
# =============================================================================
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'

$isAdm = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
  [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdm) {
  Write-Host 'Punkt przywracania wymaga uprawnien administratora - potwierdz w oknie UAC.' -ForegroundColor Yellow
  try {
    Start-Process -FilePath powershell.exe -Verb RunAs -ErrorAction Stop -ArgumentList @(
      '-NoProfile', '-ExecutionPolicy', 'Bypass', '-NoExit', '-File', ('"{0}"' -f $PSCommandPath))
    Write-Host 'Skrypt dziala w nowym oknie (administrator). To okno mozna zamknac.' -ForegroundColor Green
  } catch {
    Write-Host 'BLAD: brak zgody na uprawnienia administratora - przerwano.' -ForegroundColor Red
    Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue
  }
  return
}

try { $Host.UI.RawUI.WindowTitle = 'Punkt przywracania' } catch {}
$osn = (Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue).Caption
Write-Host "== Punkt przywracania: $osn ==" -ForegroundColor White

$sysDrive = $env:SystemDrive.TrimEnd(':')
$srKey = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
$polKey = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows NT\SystemRestore'

function Pytaj([string]$Tekst) {
  try { while ([Console]::KeyAvailable) { [void][Console]::ReadKey($true) } } catch {}
  Read-Host $Tekst
}
function Zakoncz([string]$Tekst, [string]$Kolor) {
  Write-Host ''
  Write-Host $Tekst -ForegroundColor $Kolor
  Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue
}
function Format-Size($bytes) {
  $b = [double]$bytes
  if ($b -ge 1GB) { '{0:N1} GB' -f ($b / 1GB) } else { '{0:N0} MB' -f ($b / 1MB) }
}
function Get-Punkty {
  @(Get-ComputerRestorePoint -ErrorAction SilentlyContinue | Sort-Object SequenceNumber)
}
function Get-Data($Punkt) {
  try { [Management.ManagementDateTimeConverter]::ToDateTime($Punkt.CreationTime) } catch { $null }
}
# Miejsce na kopie w tle (punkty przywracania) dla dysku systemowego
function Get-Magazyn {
  $vol = Get-CimInstance Win32_Volume -Filter "DriveLetter='$($sysDrive):'" -ErrorAction SilentlyContinue
  if (-not $vol) { return $null }
  Get-CimInstance Win32_ShadowStorage -ErrorAction SilentlyContinue |
    Where-Object { $_.Volume.DeviceID -eq $vol.DeviceID } | Select-Object -First 1
}

# ------------------------------------------------------------ STAN ---
$pol = Get-ItemProperty $polKey -ErrorAction SilentlyContinue
if ($pol.DisableSR -eq 1 -or $pol.DisableConfig -eq 1) {
  Zakoncz 'Przywracanie systemu jest wylaczone zasadami grupy (komputer firmowy?) - nie da sie utworzyc punktu.' 'Red'
  return
}

Write-Host ''
Write-Host "-> Ochrona systemu na $($sysDrive):" -ForegroundColor Cyan
$wlaczona = (Get-ItemProperty $srKey -ErrorAction SilentlyContinue).RPSessionInterval -eq 1
$mag = Get-Magazyn
if ($wlaczona -and $mag) {
  $max = if ($mag.MaxSpace -ge [uint64]::MaxValue / 2) { 'bez limitu' } else { Format-Size $mag.MaxSpace }
  Write-Host "   wlaczona; miejsce na punkty: zajete $(Format-Size $mag.UsedSpace) z $max"
} elseif ($wlaczona) {
  Write-Host '   wlaczona, ale bez przydzielonego miejsca - przydzielam do 5% dysku'
  & vssadmin.exe resize shadowstorage "/for=$($sysDrive):" "/on=$($sysDrive):" '/maxsize=5%' | Out-Null
} else {
  Write-Host '   WYLACZONA' -ForegroundColor Yellow
  if ((Pytaj "   Wlaczyc ochrone systemu na $($sysDrive): (do 5% dysku na punkty przywracania)? [t/N]") -notmatch '^[tTyY]') {
    Zakoncz 'Bez ochrony systemu nie da sie utworzyc punktu przywracania.' 'Yellow'
    return
  }
  try {
    Enable-ComputerRestore -Drive "$($sysDrive):\" -ErrorAction Stop
    $mag = Get-Magazyn
    $rozm = if ($mag) { [double]$mag.MaxSpace } else { 0 }
    $vol = Get-CimInstance Win32_Volume -Filter "DriveLetter='$($sysDrive):'" -ErrorAction SilentlyContinue
    if ($vol -and $rozm -lt $vol.Capacity * 0.03) {
      & vssadmin.exe resize shadowstorage "/for=$($sysDrive):" "/on=$($sysDrive):" '/maxsize=5%' | Out-Null
    }
    Write-Host '   wlaczona' -ForegroundColor Green
  } catch {
    Zakoncz "BLAD: nie udalo sie wlaczyc ochrony systemu - $($_.Exception.Message)" 'Red'
    return
  }
}

$free = [double](Get-PSDrive -Name $sysDrive -ErrorAction SilentlyContinue).Free
if ($free -gt 0 -and $free -lt 1GB) {
  Write-Host "   UWAGA: malo wolnego miejsca ($(Format-Size $free)) - punkt moze sie nie utworzyc." -ForegroundColor Yellow
}

# ------------------------------------------------------------ PUNKT ---
$przed = Get-Punkty
$ostatni = $przed | Select-Object -Last 1
if ($ostatni) { Write-Host "   ostatni punkt: $('{0:yyyy-MM-dd HH:mm}' -f (Get-Data $ostatni)) - $($ostatni.Description)" }

Write-Host ''
$domyslny = 'Punkt reczny {0:yyyy-MM-dd HH:mm}' -f (Get-Date)
$opis = (Pytaj "Opis punktu (Enter = '$domyslny')").Trim()
if (-not $opis) { $opis = $domyslny }

Write-Host ''
Write-Host '-> Tworzenie punktu przywracania (zwykle 1-3 minuty)' -ForegroundColor Cyan
# Windows tworzy najwyzej jeden punkt na 24 h - na chwile zdejmujemy ten limit
$freqOld = (Get-ItemProperty $srKey -Name SystemRestorePointCreationFrequency -ErrorAction SilentlyContinue).SystemRestorePointCreationFrequency
$blad = ''
try {
  Set-ItemProperty $srKey -Name SystemRestorePointCreationFrequency -Value 0 -Type DWord -ErrorAction Stop
  Checkpoint-Computer -Description $opis -RestorePointType MODIFY_SETTINGS -ErrorAction Stop -WarningAction SilentlyContinue
} catch { $blad = $_.Exception.Message }
finally {
  if ($null -eq $freqOld) { Remove-ItemProperty $srKey -Name SystemRestorePointCreationFrequency -ErrorAction SilentlyContinue }
  else { Set-ItemProperty $srKey -Name SystemRestorePointCreationFrequency -Value $freqOld -Type DWord -ErrorAction SilentlyContinue }
}

$po = Get-Punkty
$maxSeq = if ($przed.Count) { ($przed | Measure-Object SequenceNumber -Maximum).Maximum } else { -1 }
$nowy = $po | Where-Object { $_.SequenceNumber -gt $maxSeq } | Select-Object -Last 1

if ($nowy) {
  Write-Host ("   utworzono: {0:yyyy-MM-dd HH:mm} - {1}" -f (Get-Data $nowy), $nowy.Description) -ForegroundColor Green
} else {
  Write-Host "   BLAD: punkt nie powstal$(if ($blad) { " - $blad" })" -ForegroundColor Red
  Write-Host '   Sprawdz, czy dziala usluga Kopiowanie woluminow w tle (VSS) i czy jest wolne miejsce na dysku.' -ForegroundColor DarkGray
}

Write-Host ''
Write-Host 'Ostatnie punkty przywracania:' -ForegroundColor White
foreach ($p in ($po | Select-Object -Last 5)) {
  Write-Host ('   {0:yyyy-MM-dd HH:mm}  {1}' -f (Get-Data $p), $p.Description)
}
if (-not $po.Count) { Write-Host '   brak' }

Write-Host ''
Write-Host 'Jak przywrocic: Win+R > rstrui. Gdy Windows nie startuje: Rozwiazywanie problemow >' -ForegroundColor DarkGray
Write-Host 'Opcje zaawansowane > Przywracanie systemu. Pliki uzytkownika (dokumenty, zdjecia) nie sa zmieniane.' -ForegroundColor DarkGray

if ($nowy) { Zakoncz '== Gotowe: punkt przywracania utworzony ==' 'Green' }
else { Zakoncz '== Nie udalo sie utworzyc punktu przywracania ==' 'Red' }
