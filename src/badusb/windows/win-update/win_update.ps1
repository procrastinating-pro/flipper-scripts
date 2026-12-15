# =============================================================================
#  win_update.ps1 - aktualizacja Windows:
#    Windows Update (system, poprawki, sterowniki), aplikacje (winget),
#    aplikacje ze Sklepu Microsoft, sygnatury Microsoft Defender.
#  Wymaga uprawnien administratora - sam prosi o nie oknem UAC.
#  Po zakonczeniu usuwa swoj plik; jesli trzeba, proponuje restart.
#  Tylko znaki ASCII: Windows PowerShell 5.1 czyta pliki bez BOM jako ANSI.
# =============================================================================
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'

$isAdm = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
  [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdm) {
  Write-Host 'Aktualizacja wymaga uprawnien administratora - potwierdz w oknie UAC.' -ForegroundColor Yellow
  try {
    Start-Process -FilePath powershell.exe -Verb RunAs -ErrorAction Stop -ArgumentList @(
      '-NoProfile', '-ExecutionPolicy', 'Bypass', '-NoExit', '-File', ('"{0}"' -f $PSCommandPath))
    Write-Host 'Aktualizacja dziala w nowym oknie (administrator). To okno mozna zamknac.' -ForegroundColor Green
  } catch {
    Write-Host 'BLAD: brak zgody na uprawnienia administratora - aktualizacja przerwana.' -ForegroundColor Red
    Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue
  }
  return
}

try { $Host.UI.RawUI.WindowTitle = 'Aktualizacja Windows' } catch {}
$cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue
$osn = (Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue).Caption
Write-Host ("== Aktualizacja: {0} {1} (build {2}.{3}) ==" -f $osn, $cv.DisplayVersion, $cv.CurrentBuild, $cv.UBR)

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

# Nie pozwol usnac komputerowi w trakcie aktualizacji
try {
  Add-Type -Namespace WinUpd -Name Power -ErrorAction Stop -MemberDefinition `
    '[DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint esFlags);'
  [void][WinUpd.Power]::SetThreadExecutionState([uint32]2147483649)
} catch {}

Krok 'Windows Update' {
  $sess = New-Object -ComObject Microsoft.Update.Session
  $sess.ClientApplicationID = 'win_update.ps1'
  Write-Host '   Szukanie aktualizacji (moze potrwac kilka minut)...'
  $found = $sess.CreateUpdateSearcher().Search('IsInstalled=0 and IsHidden=0')
  $list = New-Object -ComObject Microsoft.Update.UpdateColl
  foreach ($u in $found.Updates) {
    # Pomijamy opcjonalne (np. podglad, aktualizacja wersji) i wymagajace odpowiedzi
    if ($u.BrowseOnly -or $u.InstallationBehavior.CanRequestUserInput) { continue }
    if (-not $u.EulaAccepted) { $u.AcceptEula() }
    [void]$list.Add($u)
    Write-Host "   + $($u.Title)"
  }
  if ($list.Count -eq 0) { Write-Host '   Brak nowych aktualizacji'; return }

  Write-Host "   Pobieranie ($($list.Count))..."
  $dl = $sess.CreateUpdateDownloader()
  $dl.Updates = $list
  [void]$dl.Download()
  $todo = New-Object -ComObject Microsoft.Update.UpdateColl
  foreach ($u in $list) { if ($u.IsDownloaded) { [void]$todo.Add($u) } }
  if ($todo.Count -eq 0) { throw 'nie udalo sie pobrac aktualizacji' }

  Write-Host "   Instalowanie ($($todo.Count))... nie wylaczaj komputera"
  $inst = $sess.CreateUpdateInstaller()
  $inst.Updates = $todo
  $res = $inst.Install()
  $txt = @{ 2 = 'OK'; 3 = 'OK z bledami'; 4 = 'BLAD'; 5 = 'przerwano' }
  for ($k = 0; $k -lt $todo.Count; $k++) {
    $rc = $res.GetUpdateResult($k).ResultCode
    $t = if ($txt.ContainsKey([int]$rc)) { $txt[[int]$rc] } else { "kod $rc" }
    $col = if ($rc -eq 2) { 'Green' } elseif ($rc -eq 3) { 'Yellow' } else { 'Red' }
    Write-Host ("   [{0}] {1}" -f $t, $todo.Item($k).Title) -ForegroundColor $col
    if ($rc -ge 4) { $script:bledy++ }
  }
  if ($res.RebootRequired) { $script:restart = $true }
}

Krok 'Aplikacje (winget)' {
  if (-not (Get-Command winget.exe -ErrorAction SilentlyContinue)) {
    Write-Host '   winget niedostepny (zainstaluj "Instalator aplikacji" ze Sklepu) - pomijam'
    return
  }
  & winget.exe upgrade --all --silent --accept-source-agreements --accept-package-agreements
  if ($LASTEXITCODE -ne 0) {
    Write-Host ('   UWAGA: winget zakonczyl sie kodem 0x{0:X8} - czesc aplikacji mogla sie nie zaktualizowac' -f $LASTEXITCODE) -ForegroundColor Yellow
  }
}

Krok 'Sklep Microsoft' {
  try {
    $am = Get-CimInstance -Namespace 'root/cimv2/mdm/dmmap' -ClassName 'MDM_EnterpriseModernAppManagement_AppManagement01' -ErrorAction Stop
    [void](Invoke-CimMethod -InputObject $am -MethodName UpdateScanMethod -ErrorAction Stop)
    Write-Host '   Zlecono aktualizacje aplikacji ze Sklepu (instaluja sie w tle)'
  } catch {
    Write-Host '   Nie udalo sie zlecic aktualizacji - otworz Sklep > Biblioteka > Pobierz aktualizacje' -ForegroundColor Yellow
  }
}

Krok 'Microsoft Defender (sygnatury)' {
  $mp = $null
  try { $mp = Get-MpComputerStatus -ErrorAction Stop } catch {}
  if (-not $mp -or -not $mp.AntivirusEnabled) { Write-Host '   Defender nieaktywny (inny antywirus) - pomijam'; return }
  Update-MpSignature -ErrorAction Stop
  Write-Host '   Sygnatury aktualne'
}

try { [void][WinUpd.Power]::SetThreadExecutionState([uint32]2147483648) } catch {}

Write-Host ''
if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') { $script:restart = $true }
if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') { $script:restart = $true }
if ($script:restart) { Write-Host 'UWAGA: wymagany restart systemu' -ForegroundColor Yellow }
if ($script:bledy -eq 0) { Write-Host '== Gotowe: system zaktualizowany ==' -ForegroundColor Green }
else { Write-Host "== Zakonczono z bledami: $($script:bledy) ==" -ForegroundColor Red }

Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue

if ($script:restart) {
  try { while ([Console]::KeyAvailable) { [void][Console]::ReadKey($true) } } catch {}
  $a = Read-Host 'Uruchomic ponownie teraz? [t/N]'
  if ($a -match '^[tTyY]') {
    & shutdown.exe /r /t 30 /c 'Restart po aktualizacji (anuluj: shutdown /a)'
    Write-Host 'Restart za 30 s. Zapisz otwarte pliki. Anulowanie: shutdown /a'
  }
}
