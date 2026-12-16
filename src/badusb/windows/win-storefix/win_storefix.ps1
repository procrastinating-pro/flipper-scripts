# =============================================================================
#  win_storefix.ps1 - naprawa Sklepu Microsoft i aplikacji:
#    diagnoza (zegar, uslugi, Sklep i App Installer/winget), reset cache Sklepu
#    (wsreset), ponowna rejestracja Sklepu i jego skladnikow; brakujacy Sklep
#    lub winget instaluje po potwierdzeniu; ponowna rejestracja wszystkich
#    aplikacji tylko po potwierdzeniu.
#  Dziala bez administratora (aplikacje rejestruje sie dla biezacego konta).
#  Po zakonczeniu usuwa swoj plik.
#  Tylko znaki ASCII: Windows PowerShell 5.1 czyta pliki bez BOM jako ANSI.
# =============================================================================
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'

try { $Host.UI.RawUI.WindowTitle = 'Naprawa Sklepu Microsoft' } catch {}
$osn = (Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue).Caption
Write-Host "== Naprawa Sklepu Microsoft i aplikacji: $osn ==" -ForegroundColor White

$script:bledy = 0
# Sklep i pakiety, od ktorych zalezy pobieranie i instalowanie aplikacji
$sklep = 'Microsoft.WindowsStore', 'Microsoft.StorePurchaseApp', 'Microsoft.DesktopAppInstaller',
  'Microsoft.Services.Store.Engagement', 'Microsoft.WindowsAppRuntime*', 'Microsoft.UI.Xaml*', 'Microsoft.VCLibs*', 'Microsoft.NET.Native*'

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
# Ponowna rejestracja pakietu z jego manifestu; $true gdy sie udalo
function Register-Pkg($Pkg) {
  $m = Join-Path $Pkg.InstallLocation 'AppxManifest.xml'
  if (-not $Pkg.InstallLocation -or -not (Test-Path -LiteralPath $m)) { return $false }
  try { Add-AppxPackage -DisableDevelopmentMode -Register $m -ErrorAction Stop; $true } catch { $false }
}

# --------------------------------------------------------- DIAGNOZA ---
Krok 'Diagnoza' {
  # Zly czas systemowy psuje logowanie do Sklepu i pobieranie (certyfikaty)
  $w = @(& w32tm.exe /stripchart /computer:time.windows.com /samples:1 /dataonly 2>$null)
  $off = $w | Where-Object { $_ -match ',\s*([+-]?\d+[\.,]\d+)s' } | Select-Object -Last 1
  if ($off -and $off -match ',\s*([+-]?\d+[\.,]\d+)s') {
    $s = [math]::Abs([double]($Matches[1] -replace ',', '.'))
    if ($s -gt 300) { Write-Host ("   ! zegar systemowy rozni sie o {0:N0} s - ustaw date i godzine automatycznie (Ustawienia > Czas i jezyk)" -f $s) -ForegroundColor Yellow }
    else { Write-Host ("   zegar systemowy OK (roznica {0:N1} s)" -f $s) }
  } else { Write-Host '   nie udalo sie sprawdzic zegara (brak internetu?)' -ForegroundColor Yellow }

  foreach ($n in 'InstallService', 'wuauserv', 'BITS', 'ClipSVC', 'AppXSvc') {
    $sv = Get-Service -Name $n -ErrorAction SilentlyContinue
    if (-not $sv) { continue }
    if ($sv.StartType -eq 'Disabled') {
      Write-Host "   ! usluga $n ($($sv.DisplayName)) jest wylaczona - Sklep bez niej nie pobiera aplikacji" -ForegroundColor Yellow
      if ($n -in 'wuauserv', 'BITS') { Write-Host '     napraw skryptem reset-wu-windows.txt (przywraca uslugi Windows Update)' -ForegroundColor DarkGray }
    }
  }
  $pol = Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\WindowsStore' -ErrorAction SilentlyContinue
  if ($pol.RemoveWindowsStore -eq 1 -or $pol.DisableStoreApps -eq 1) {
    Write-Host '   ! Sklep jest wylaczony zasadami grupy (komputer firmowy?) - naprawa moze nie pomoc' -ForegroundColor Yellow
  }
}

# -------------------------------------------------- BRAKUJACE PAKIETY ---
$store = Get-AppxPackage -Name Microsoft.WindowsStore -ErrorAction SilentlyContinue
if (-not $store) {
  Write-Host ''
  Write-Host 'Sklep Microsoft nie jest zainstalowany.' -ForegroundColor Yellow
  if (Pytaj 'Zainstalowac Sklep Microsoft (wsreset -i, pobiera z internetu)? [t/N]') {
    Krok 'Instalacja Sklepu Microsoft' {
      Start-Process wsreset.exe -ArgumentList '-i' -Wait -ErrorAction Stop
      Write-Host '   zlecono instalacje - Sklep pojawi sie w menu Start za kilka minut (instaluje sie w tle)'
    }
  }
}
if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
  Write-Host ''
  Write-Host 'Brak menedzera pakietow winget (pakiet App Installer).' -ForegroundColor Yellow
  if (Pytaj 'Zainstalowac App Installer (winget)? [t/N]') {
    Krok 'Instalacja App Installer (winget)' {
      Add-AppxPackage -RegisterByFamilyName -MainPackage Microsoft.DesktopAppInstaller_8wekyb3d8bbwe -ErrorAction Stop
      Write-Host '   zainstalowany (winget zadziala w nowym oknie PowerShell)'
    }
  }
}

# ------------------------------------------------------------ NAPRAWA ---
Krok 'Reset cache Sklepu (wsreset)' {
  if (-not (Get-AppxPackage -Name Microsoft.WindowsStore -ErrorAction SilentlyContinue)) { Write-Host '   brak Sklepu - pomijam'; return }
  $p = Start-Process wsreset.exe -PassThru -ErrorAction Stop
  if (-not $p.WaitForExit(120000)) { Write-Host '   wsreset dziala dluzej niz 2 minuty - zostawiam go w tle' -ForegroundColor Yellow }
  else { Write-Host '   cache wyczyszczony (Sklep otworzy sie sam - mozna go zamknac)' }
}

Krok 'Ponowna rejestracja Sklepu i jego skladnikow' {
  $pk = @(Get-AppxPackage -ErrorAction SilentlyContinue | Where-Object { $n = $_.Name; @($sklep | Where-Object { $n -like $_ }).Count } |
      Sort-Object Name, Version -Unique)
  $ok = 0; $zle = @()
  foreach ($p in $pk) { if (Register-Pkg $p) { $ok++ } else { $zle += $p.Name } }
  Write-Host "   zarejestrowano: $ok z $($pk.Count)"
  if ($zle.Count) { Write-Host "   nie udalo sie: $(($zle | Sort-Object -Unique) -join ', ') (zwykle dlatego, ze sa uzywane)" -ForegroundColor Yellow }
}

Write-Host ''
if (Pytaj 'Zarejestrowac ponownie WSZYSTKIE aplikacje (Kalkulator, Zdjecia, Ustawienia...; kilka minut)? [t/N]') {
  Krok 'Ponowna rejestracja wszystkich aplikacji' {
    $pk = @(Get-AppxPackage -ErrorAction SilentlyContinue | Where-Object { -not $_.IsFramework -and $_.SignatureKind -ne 'Developer' })
    $ok = 0; $zle = 0; $i = 0
    foreach ($p in $pk) {
      $i++
      Write-Host ("`r   {0}/{1}  " -f $i, $pk.Count) -NoNewline
      if (Register-Pkg $p) { $ok++ } else { $zle++ }
    }
    Write-Host ''
    Write-Host "   zarejestrowano: $ok, nie udalo sie: $zle (aplikacje uzywane w tej chwili sa pomijane)"
  }
}

Write-Host ''
if ($script:bledy -eq 0) { Write-Host '== Gotowe: Sklep i aplikacje naprawione ==' -ForegroundColor Green }
else { Write-Host "== Zakonczono z bledami: $($script:bledy) ==" -ForegroundColor Red }
Write-Host 'Jesli Sklep nadal nie dziala: wyloguj sie i zaloguj ponownie albo uruchom ponownie komputer.' -ForegroundColor DarkGray
Write-Host 'Dalsze kroki: reset-wu-windows.txt (uslugi aktualizacji), naprawa-windows.txt (pliki systemowe).' -ForegroundColor DarkGray

Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue
