# =============================================================================
#  win_memtest.ps1 - test pamieci RAM (Diagnostyka pamieci systemu Windows):
#    pokazuje moduly RAM i wyniki poprzednich testow z dziennika, a po
#    potwierdzeniu planuje test przy nastepnym uruchomieniu (jak mdsched)
#    i proponuje restart. Po tescie uruchom skrypt ponownie, zeby zobaczyc wynik.
#  Wymaga uprawnien administratora - sam prosi o nie oknem UAC.
#  Po zakonczeniu usuwa swoj plik.
#  Tylko znaki ASCII: Windows PowerShell 5.1 czyta pliki bez BOM jako ANSI.
# =============================================================================
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'

$isAdm = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
  [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdm) {
  Write-Host 'Test pamieci wymaga uprawnien administratora - potwierdz w oknie UAC.' -ForegroundColor Yellow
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

try { $Host.UI.RawUI.WindowTitle = 'Test pamieci RAM' } catch {}
Write-Host '== Test pamieci RAM ==' -ForegroundColor White

function Pytaj([string]$Tekst) {
  try { while ([Console]::KeyAvailable) { [void][Console]::ReadKey($true) } } catch {}
  (Read-Host $Tekst) -match '^[tTyY]'
}
function Zakoncz { Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue }

# ---------------------------------------------------------- MODULY ---
Write-Host ''
Write-Host '-> Zainstalowana pamiec' -ForegroundColor Cyan
$mods = @(Get-CimInstance Win32_PhysicalMemory -ErrorAction SilentlyContinue)
$typy = @{ 20 = 'DDR'; 21 = 'DDR2'; 24 = 'DDR3'; 26 = 'DDR4'; 34 = 'DDR5'; 35 = 'LPDDR5' }
foreach ($m in $mods) {
  $t = $typy[[int]$m.SMBIOSMemoryType]
  $v = if ($m.ConfiguredClockSpeed) { $m.ConfiguredClockSpeed } else { $m.Speed }
  Write-Host ('   {0,-16} {1,3} GB  {2} {3} MT/s  {4} {5}' -f $m.DeviceLocator, [math]::Round($m.Capacity / 1GB), $t, $v,
      "$($m.Manufacturer)".Trim(), "$($m.PartNumber)".Trim())
}
$suma = ($mods | Measure-Object Capacity -Sum).Sum
$widzi = (Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue).TotalPhysicalMemory
if ($suma) { Write-Host ('   razem: {0} GB (dostepne dla systemu: {1:N1} GB)' -f [math]::Round($suma / 1GB), ($widzi / 1GB)) }

# ---------------------------------------------------------- WYNIKI ---
Write-Host ''
Write-Host '-> Poprzednie testy (dziennik System)' -ForegroundColor Cyan
$ev = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-MemoryDiagnostics-Results' } `
    -MaxEvents 5 -ErrorAction SilentlyContinue)
if (-not $ev.Count) { Write-Host '   brak - test nie byl jeszcze uruchamiany (albo dziennik zostal wyczyszczony)' }
foreach ($e in $ev) {
  switch ($e.Id) {
    1201 { Write-Host ('   {0:yyyy-MM-dd HH:mm}  brak bledow pamieci' -f $e.TimeCreated) -ForegroundColor Green }
    1202 { Write-Host ('   {0:yyyy-MM-dd HH:mm}  WYKRYTO BLEDY PAMIECI - problem sprzetowy' -f $e.TimeCreated) -ForegroundColor Red }
    default { Write-Host ('   {0:yyyy-MM-dd HH:mm}  zdarzenie {1}: {2}' -f $e.TimeCreated, $e.Id, (("$($e.Message)" -split "`r?`n")[0])) }
  }
}
if ($ev.Count -and $ev[0].Id -eq 1202) {
  Write-Host '   Co dalej: wyjmij i wloz moduly ponownie; testuj je pojedynczo, zeby znalezc uszkodzony.' -ForegroundColor Yellow
  Write-Host '   Jesli RAM jest podkrecony (XMP/EXPO), sprawdz test na ustawieniach domyslnych w BIOS/UEFI.' -ForegroundColor Yellow
}

$bcd = (& bcdedit.exe /enum '{bootmgr}' 2>$null) -join "`n"
$zaplanowany = $bcd -match 'bootsequence\s+\{memdiag\}'
if ($zaplanowany) {
  Write-Host ''
  Write-Host 'Test jest juz zaplanowany na nastepne uruchomienie.' -ForegroundColor Yellow
}

# ------------------------------------------------------------ TEST ---
Write-Host ''
Write-Host 'Test standardowy trwa zwykle 15-30 minut (dluzej przy duzej ilosci RAM). Podczas testu nie da sie' -ForegroundColor DarkGray
Write-Host 'uzywac komputera; F1 w trakcie zmienia tryb (Rozszerzony - dokladniejszy, kilka godzin), Esc przerywa.' -ForegroundColor DarkGray
Write-Host 'Po tescie Windows uruchomi sie normalnie i pokaze powiadomienie z wynikiem.' -ForegroundColor DarkGray
if (-not $zaplanowany) {
  if (-not (Pytaj 'Zaplanowac test pamieci przy nastepnym uruchomieniu? [t/N]')) { Zakoncz; Write-Host 'Bez zmian.'; return }
  & bcdedit.exe /bootsequence '{memdiag}' | Out-Null
  if ($LASTEXITCODE -ne 0) {
    Write-Host "BLAD: nie udalo sie zaplanowac testu (bcdedit, kod $LASTEXITCODE) - uruchom recznie: mdsched" -ForegroundColor Red
    Zakoncz; return
  }
  Write-Host 'Test zaplanowany.' -ForegroundColor Green
}

Zakoncz
if (Pytaj 'Uruchomic ponownie teraz? [t/N]') {
  & shutdown.exe /r /t 30 /c 'Restart - test pamieci RAM (anuluj: shutdown /a)'
  Write-Host 'Restart za 30 s. Zapisz otwarte pliki. Anulowanie: shutdown /a'
} else {
  Write-Host 'Test wykona sie przy najblizszym restarcie. Po nim uruchom ten skrypt ponownie, zeby zobaczyc wynik.'
}
