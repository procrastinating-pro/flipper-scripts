# =============================================================================
#  win_reports.ps1 - raporty o komputerze do pliku:
#    system (systeminfo, msinfo32, dxdiag), dyski, sterowniki i urzadzenia
#    z problemami, programy, autostart, procesy i uslugi, siec (z raportem
#    Wi-Fi), aktualizacje, zabezpieczenia, bledy z dziennikow (+ pliki .evtx),
#    bateria i zuzycie energii, zrzuty awarii (minidump).
#  Wszystko trafia do folderu Raport-<komputer>-<data> na pulpicie i do ZIP-a.
#  Niczego nie zmienia w systemie i niczego nie wysyla.
#  Prosi o uprawnienia administratora oknem UAC; bez nich zbiera to, co moze.
#  Po zakonczeniu usuwa swoj plik.
#  Tylko znaki ASCII: Windows PowerShell 5.1 czyta pliki bez BOM jako ANSI.
# =============================================================================
param([switch]$NoElevate)

$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
$self = $PSCommandPath

$isAdm = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
  [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdm -and -not $NoElevate) {
  Write-Host 'Pelny raport wymaga uprawnien administratora - potwierdz w oknie UAC.' -ForegroundColor Yellow
  try {
    Start-Process -FilePath powershell.exe -Verb RunAs -ErrorAction Stop -ArgumentList @(
      '-NoProfile', '-ExecutionPolicy', 'Bypass', '-NoExit', '-File', ('"{0}"' -f $self))
    Write-Host 'Raport tworzy sie w nowym oknie (administrator). To okno mozna zamknac.' -ForegroundColor Green
    return
  } catch {
    Write-Host 'Brak zgody - zbieram tylko to, co nie wymaga administratora.' -ForegroundColor Yellow
  }
}

try { $Host.UI.RawUI.WindowTitle = 'Raporty Windows' } catch {}
$osn = (Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue).Caption
Write-Host "== Raporty: $osn ==" -ForegroundColor White

$t0 = Get-Date
$nazwa = 'Raport-{0}-{1:yyyyMMdd-HHmm}' -f $env:COMPUTERNAME, $t0
$dir = Join-Path ([Environment]::GetFolderPath('Desktop')) $nazwa
New-Item -ItemType Directory -Path $dir -Force | Out-Null
Write-Host "Folder: $dir" -ForegroundColor DarkGray

$script:spis = New-Object System.Collections.ArrayList
$script:bledy = 0
$tydzien = $t0.AddDays(-7)

# Jedna pozycja raportu. Blok zwraca tekst zapisywany do $Plik; z -Sam blok sam tworzy plik(i) $Plik.
function Raport([string]$Opis, [string]$Plik, [scriptblock]$Blok, [switch]$Admin, [switch]$Sam) {
  Write-Host ('   {0,-46}' -f $Opis) -NoNewline
  if ($Admin -and -not $isAdm) {
    Write-Host 'pominiete (administrator)' -ForegroundColor DarkGray
    [void]$script:spis.Add(('{0,-34} {1} - pominiete, wymaga administratora' -f $Plik, $Opis)); return
  }
  $s = Get-Date
  try {
    $out = & $Blok
    if (-not $Sam) { $out | Out-File -LiteralPath (Join-Path $dir $Plik) -Encoding UTF8 -Width 250 -ErrorAction Stop }
    Write-Host ('OK ({0:N0} s)' -f ((Get-Date) - $s).TotalSeconds) -ForegroundColor Green
    [void]$script:spis.Add(('{0,-34} {1}' -f $Plik, $Opis))
  } catch {
    Write-Host "BLAD: $($_.Exception.Message)" -ForegroundColor Red
    [void]$script:spis.Add(('{0,-34} {1} - BLAD: {2}' -f $Plik, $Opis, $_.Exception.Message))
    $script:bledy++
  }
}
function Naglowek([string]$Tekst) { ''; ('=' * 78); $Tekst; ('=' * 78) }
function Tabela($Obiekty) { $Obiekty | Format-Table -AutoSize | Out-String -Width 250 }
function Lista($Obiekty) { $Obiekty | Format-List | Out-String -Width 250 }
# Program, ktory sam zapisuje plik; przerywany po $Sek sekundach
function Uruchom([string]$Exe, [string]$Argumenty, [int]$Sek, [string]$Wynik) {
  $p = Start-Process -FilePath $Exe -ArgumentList $Argumenty -PassThru -WindowStyle Hidden -ErrorAction Stop
  if (-not $p.WaitForExit($Sek * 1000)) {
    try { $p.Kill() } catch {}
    throw "przekroczony czas ($Sek s)"
  }
  if (-not (Test-Path -LiteralPath $Wynik)) { throw "brak pliku wynikowego (kod $($p.ExitCode))" }
}
function Bledy-Dziennika([string]$Log) {
  $ev = @(Get-WinEvent -FilterHashtable @{ LogName = $Log; Level = 1, 2; StartTime = $tydzien } -MaxEvents 500 -ErrorAction SilentlyContinue)
  "Bledy i zdarzenia krytyczne ($Log) od $('{0:yyyy-MM-dd}' -f $tydzien): $($ev.Count)"
  ''
  'Najczestsze:'
  Tabela ($ev | Group-Object ProviderName, Id | Sort-Object Count -Descending | Select-Object -First 15 Count, Name)
  'Wszystkie:'
  foreach ($e in $ev) {
    $m = "$($e.Message)" -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -First 1
    '{0:yyyy-MM-dd HH:mm:ss}  {1,-8} {2} [{3}]: {4}' -f $e.TimeCreated, $e.LevelDisplayName, $e.ProviderName, $e.Id, $m
  }
}

$bat = @(Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue)

Write-Host ''
Write-Host '-> Zbieranie raportow (zwykle 3-6 minut)' -ForegroundColor Cyan

Raport 'System (systeminfo)' '01-system.txt' {
  $os = Get-CimInstance Win32_OperatingSystem
  $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue
  "Raport utworzony: $('{0:yyyy-MM-dd HH:mm}' -f $t0)"
  "Wersja: $($cv.DisplayVersion) (build $($cv.CurrentBuild).$($cv.UBR))"
  "Czas pracy od ostatniego uruchomienia: $(((Get-Date) - $os.LastBootUpTime).ToString('d\d\ h\h\ m\m'))"
  "Administrator: $isAdm"
  ''
  & systeminfo.exe
}
Raport 'Pelne informacje o systemie (msinfo32)' '02-msinfo32.txt' {
  $f = Join-Path $dir '02-msinfo32.txt'
  Uruchom 'msinfo32.exe' ('/report "{0}"' -f $f) 300 $f
} -Sam
Raport 'Grafika, dzwiek, DirectX (dxdiag)' '03-dxdiag.txt' {
  $f = Join-Path $dir '03-dxdiag.txt'
  Uruchom 'dxdiag.exe' ('/t "{0}"' -f $f) 120 $f
} -Sam
Raport 'Dyski i woluminy' '04-dyski.txt' {
  Naglowek 'Dyski fizyczne'
  Tabela (Get-PhysicalDisk | Select-Object DeviceId, FriendlyName, MediaType, BusType, HealthStatus, OperationalStatus,
      @{ n = 'GB'; e = { [math]::Round($_.Size / 1GB) } })
  if ($isAdm) {
    Naglowek 'Liczniki niezawodnosci (SMART)'
    Lista (Get-PhysicalDisk | Get-StorageReliabilityCounter -ErrorAction SilentlyContinue | Select-Object DeviceId, Temperature,
        TemperatureMax, Wear, PowerOnHours, ReadErrorsTotal, ReadErrorsUncorrected, WriteErrorsTotal, WriteErrorsUncorrected)
  }
  Naglowek 'Woluminy'
  Tabela (Get-Volume | Where-Object { $_.DriveLetter -or $_.FileSystemLabel } | Select-Object DriveLetter, FileSystemLabel,
      FileSystem, HealthStatus, @{ n = 'GB'; e = { [math]::Round($_.Size / 1GB, 1) } },
      @{ n = 'WolneGB'; e = { [math]::Round($_.SizeRemaining / 1GB, 1) } })
  if ($isAdm) {
    Naglowek 'BitLocker (tylko stan, bez kluczy odzyskiwania)'
    Tabela (Get-BitLockerVolume -ErrorAction SilentlyContinue | Select-Object MountPoint, VolumeStatus, ProtectionStatus, EncryptionPercentage)
  }
}
Raport 'Sterowniki' '05-sterowniki.csv' { & driverquery.exe /v /fo csv }
Raport 'Urzadzenia z problemami' '05-urzadzenia-z-problemami.txt' {
  $d = @(Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object { $_.Status -notin 'OK', 'Unknown' })
  "Urzadzenia z problemami: $($d.Count)"
  Tabela ($d | Select-Object Status, Class, FriendlyName, InstanceId)
}
Raport 'Zainstalowane programy' '06-programy.csv' {
  $k = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
    'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*'
  Get-ItemProperty $k -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -and -not $_.SystemComponent } |
    Sort-Object DisplayName -Unique | Select-Object DisplayName, DisplayVersion, Publisher, InstallDate |
    ConvertTo-Csv -NoTypeInformation
}
Raport 'Autostart' '07-autostart.txt' {
  Naglowek 'Programy uruchamiane przy starcie'
  Tabela (Get-CimInstance Win32_StartupCommand | Select-Object Name, Location, User, Command)
  Naglowek 'Zadania harmonogramu spoza Microsoft'
  Tabela (Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object { $_.TaskPath -notlike '\Microsoft\*' -and $_.State -ne 'Disabled' } |
      Select-Object TaskName, TaskPath, State, @{ n = 'Akcja'; e = { ($_.Actions | ForEach-Object { "$($_.Execute) $($_.Arguments)" }) -join '; ' } })
}
Raport 'Procesy i uslugi' '08-procesy-uslugi.txt' {
  Naglowek 'Procesy - 30 najwiekszych (pamiec)'
  Tabela (Get-Process | Sort-Object WorkingSet64 -Descending | Select-Object -First 30 Name, Id,
      @{ n = 'PamiecMB'; e = { [math]::Round($_.WorkingSet64 / 1MB) } }, @{ n = 'CPU_s'; e = { [math]::Round($_.CPU) } }, Path)
  Naglowek 'Uslugi automatyczne, ktore nie dzialaja'
  Tabela (Get-CimInstance Win32_Service -Filter "StartMode='Auto' AND State<>'Running'" | Select-Object Name, DisplayName, State, ExitCode)
}
Raport 'Siec' '09-siec.txt' {
  Naglowek 'ipconfig /all'; & ipconfig.exe /all
  Naglowek 'Karty sieciowe'
  Tabela (Get-NetAdapter | Select-Object Name, InterfaceDescription, Status, LinkSpeed, MacAddress)
  Naglowek 'Tablica routingu'; & route.exe print
  Naglowek 'Proxy WinHTTP'; & netsh.exe winhttp show proxy
  Naglowek 'Wi-Fi'; & netsh.exe wlan show interfaces
  Naglowek 'Plik hosts (bez komentarzy)'
  Get-Content (Join-Path $env:SystemRoot 'System32\drivers\etc\hosts') -ErrorAction SilentlyContinue | Where-Object { $_ -match '^\s*[^#\s]' }
}
Raport 'Raport Wi-Fi (netsh wlan show wlanreport)' '09-wifi.html' {
  & netsh.exe wlan show wlanreport | Out-Null
  $src = Join-Path $env:ProgramData 'Microsoft\Windows\WlanReport\wlan-report-latest.html'
  if (-not (Test-Path -LiteralPath $src)) { throw 'brak raportu (komputer bez Wi-Fi?)' }
  Copy-Item -LiteralPath $src -Destination (Join-Path $dir '09-wifi.html') -ErrorAction Stop
} -Admin -Sam
Raport 'Aktualizacje' '10-aktualizacje.txt' {
  Naglowek 'Historia Windows Update (ostatnie 60)'
  $srch = (New-Object -ComObject Microsoft.Update.Session).CreateUpdateSearcher()
  $n = $srch.GetTotalHistoryCount()
  $wyn = @{ 1 = 'w toku'; 2 = 'OK'; 3 = 'OK z bledami'; 4 = 'BLAD'; 5 = 'przerwana' }
  if ($n) {
    foreach ($u in @($srch.QueryHistory(0, [math]::Min($n, 60)))) {
      '{0:yyyy-MM-dd}  {1,-12} 0x{2:X8}  {3}' -f $u.Date.ToLocalTime(), $wyn[[int]$u.ResultCode], $u.HResult, $u.Title
    }
  }
  Naglowek 'Zainstalowane poprawki (Get-HotFix)'
  Tabela (Get-HotFix | Sort-Object InstalledOn -Descending | Select-Object HotFixID, Description, InstalledOn)
}
Raport 'Zabezpieczenia' '11-zabezpieczenia.txt' {
  Naglowek 'Antywirusy (Centrum zabezpieczen)'
  Tabela (Get-CimInstance -Namespace root/SecurityCenter2 -ClassName AntiVirusProduct -ErrorAction SilentlyContinue | Select-Object displayName, productState)
  Naglowek 'Microsoft Defender'
  Lista (Get-MpComputerStatus -ErrorAction SilentlyContinue | Select-Object AMRunningMode, AntivirusEnabled, RealTimeProtectionEnabled,
      IsTamperProtected, AntivirusSignatureAge, AntivirusSignatureVersion, QuickScanAge, FullScanAge, FullScanRequired, RebootRequired)
  Naglowek 'Wykrycia Defendera'
  Tabela (Get-MpThreatDetection -ErrorAction SilentlyContinue | Sort-Object InitialDetectionTime -Descending | Select-Object -First 30 InitialDetectionTime, ThreatID, ThreatStatusID, ActionSuccess, Resources)
  Naglowek 'Zapora'
  Tabela (Get-NetFirewallProfile -ErrorAction SilentlyContinue | Select-Object Name, Enabled, DefaultInboundAction, DefaultOutboundAction)
}
Raport 'Bledy - dziennik System (7 dni)' '12-bledy-system.txt' { Bledy-Dziennika 'System' }
Raport 'Bledy - dziennik Application (7 dni)' '12-bledy-aplikacje.txt' { Bledy-Dziennika 'Application' }
Raport 'Dzienniki zdarzen .evtx (7 dni)' 'dzienniki\' {
  $ed = Join-Path $dir 'dzienniki'
  New-Item -ItemType Directory -Path $ed -Force | Out-Null
  $q = '*[System[TimeCreated[timediff(@SystemTime) <= 604800000]]]'
  foreach ($l in 'System', 'Application') {
    & wevtutil.exe epl $l (Join-Path $ed "$l.evtx") "/q:$q" /ow:true
    if ($LASTEXITCODE -ne 0) { throw "wevtutil $l - kod $LASTEXITCODE" }
  }
} -Admin -Sam
if ($bat.Count) {
  Raport 'Bateria (powercfg /batteryreport)' '13-bateria.html' {
    $f = Join-Path $dir '13-bateria.html'
    & powercfg.exe /batteryreport /output "$f" | Out-Null
    if (-not (Test-Path -LiteralPath $f)) { throw 'brak raportu' }
  } -Sam
}
Raport 'Zuzycie energii (powercfg /energy, 30 s)' '13-energia.html' {
  $f = Join-Path $dir '13-energia.html'
  # Kod wyjscia powercfg /energy to liczba znalezionych problemow - liczy sie tylko plik
  & powercfg.exe /energy /duration 30 /output "$f" | Out-Null
  if (-not (Test-Path -LiteralPath $f)) { throw 'brak raportu' }
} -Admin -Sam
Raport 'Zrzuty awarii (minidump, 5 ostatnich)' 'minidump\' {
  $md = @(Get-ChildItem (Join-Path $env:SystemRoot 'Minidump') -Filter *.dmp -ErrorAction SilentlyContinue |
      Sort-Object LastWriteTime -Descending | Select-Object -First 5)
  if (-not $md.Count) { return }
  $mdDir = Join-Path $dir 'minidump'
  New-Item -ItemType Directory -Path $mdDir -Force | Out-Null
  $md | Copy-Item -Destination $mdDir -ErrorAction Stop
} -Admin -Sam

# ------------------------------------------------------------- SPIS ---
$naglowekSpisu = @(
  "Raport komputera $env:COMPUTERNAME - $('{0:yyyy-MM-dd HH:mm}' -f $t0)"
  "System: $osn"
  "Administrator: $isAdm"
  ''
  'UWAGA: raport zawiera dane o tym komputerze i uzytkowniku (nazwy, adresy sieciowe, sieci Wi-Fi,'
  'zainstalowane programy, dzienniki zdarzen). Wysylaj go tylko osobie, ktorej ufasz.'
  ''
  'Plik                               Zawartosc'
  ('-' * 78)
)
($naglowekSpisu + $script:spis) | Out-File -LiteralPath (Join-Path $dir '00-spis.txt') -Encoding UTF8

# -------------------------------------------------------------- ZIP ---
Write-Host ''
Write-Host '-> Pakowanie do ZIP' -ForegroundColor Cyan
$zip = "$dir.zip"
$zipOk = $false
try {
  Compress-Archive -Path (Join-Path $dir '*') -DestinationPath $zip -CompressionLevel Optimal -Force -ErrorAction Stop
  $zipOk = $true
  Write-Host ('   {0} ({1:N1} MB)' -f $zip, ((Get-Item -LiteralPath $zip).Length / 1MB))
} catch { Write-Host "   BLAD: $($_.Exception.Message)" -ForegroundColor Red; $script:bledy++ }

Write-Host ''
Write-Host 'UWAGA: raport zawiera dane o komputerze i uzytkowniku (adresy sieciowe, sieci Wi-Fi, programy,' -ForegroundColor Yellow
Write-Host '       dzienniki zdarzen). Wysylaj go tylko osobie, ktorej ufasz.' -ForegroundColor Yellow
if (-not $isAdm) { Write-Host 'Bez uprawnien administratora czesc raportow pominieto (patrz 00-spis.txt).' -ForegroundColor Yellow }
Write-Host ('Czas: {0:m\:ss}' -f ((Get-Date) - $t0)) -ForegroundColor DarkGray
if ($script:bledy -eq 0) { Write-Host '== Gotowe: raport zapisany ==' -ForegroundColor Green }
else { Write-Host "== Gotowe, bledy: $($script:bledy) (patrz 00-spis.txt) ==" -ForegroundColor Yellow }

$pokaz = if ($zipOk) { $zip } else { $dir }
try { Start-Process explorer.exe -ArgumentList ('/select,"{0}"' -f $pokaz) } catch {}

Remove-Item -LiteralPath $self -Force -ErrorAction SilentlyContinue
