# =============================================================================
#  win_hwtest.ps1 - diagnostyka systemu Windows i podzespolow
#
#  Najpierw wykrywa sprzet (CIM/WMI, Storage, PnP), potem uruchamia testy
#  dopasowane do tego, co znalazl:
#    SYSTEM   - wymagany restart, historia Windows Update (ostatnia i nieudane
#               instalacje), aktywacja, w trybie -Full oczekujace aktualizacje
#    ZABEZP.  - antywirus (Defender: ochrona, wiek sygnatur, zagrozenia), zapora
#    CPU      - obciazenie wszystkich watkow + weryfikacja wynikow obliczen,
#               throttling (spadek wydajnosci, czestotliwosc pod obciazeniem)
#    RAM      - zajetosc, commit, moduly, test wzorcow zapisu/odczytu
#    DYSKI    - stan dyskow, liczniki SMART (administrator), wolne miejsce,
#               zapis z pominieciem bufora + odczyt z weryfikacja danych
#    BATERIA  - kondycja, cykle (powercfg), naladowanie, zasilacz
#    GPU/EKRAN, AUDIO, KAMERA, KLAWIATURA/MYSZ, BLUETOOTH, WI-FI, SIEC,
#    URZADZENIA (brak sterownikow), DZIENNIK ZDARZEN (WHEA, BSOD, nieoczekiwane
#    wylaczenia, bledy dysku), STABILNOSC (awarie programow, obraz systemu)
#
#  Dziala bez uprawnien administratora; z nimi (opcja -Admin albo pytanie
#  w trybie -Interactive) dochodza liczniki SMART, temperatury i obraz systemu.
#  Tylko znaki ASCII: Windows PowerShell 5.1 czyta pliki bez BOM jako ANSI.
#  Kody wyjscia: 0 = wszystko OK, 1 = ostrzezenia, 2 = bledy krytyczne
# =============================================================================
param(
  [switch]$Quick,
  [switch]$Full,
  [switch]$Interactive,
  [switch]$Admin,
  [switch]$Json,
  [switch]$NoColor,
  [switch]$NoReport,
  [switch]$Help
)

$VERSION = '1.0'

if ($Help) {
  @'
Uzycie: win_hwtest.ps1 [opcje]
  -Quick        szybki test (~30 s): krotki stres CPU, maly test RAM/dysku
  -Full         pelny test (~5 min): 2 min stresu CPU, wieksze testy RAM/dysku,
                oczekujace aktualizacje Windows Update
  -Interactive  testy z udzialem uzytkownika: glosniki, ekran (martwe piksele),
                kamera, klawiatura; pyta tez o uprawnienia administratora
  -Admin        uruchom jako administrator bez pytania (SMART, obraz systemu)
  -Json         wynik w formacie JSON
  -NoColor      bez kolorow
  -NoReport     nie zapisuj raportu do pliku w katalogu domowym
Kody wyjscia: 0 = OK, 1 = ostrzezenia, 2 = bledy krytyczne
'@
  exit 0
}

$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
try {
  [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
} catch {}

$TestMode = if ($Full) { 'full' } elseif ($Quick) { 'quick' } else { 'standard' }
switch ($TestMode) {
  'quick'    { $CpuSecs = 10;  $RamMB = 128;  $DiskMB = 256 }
  'standard' { $CpuSecs = 30;  $RamMB = 512;  $DiskMB = 1024 }
  'full'     { $CpuSecs = 120; $RamMB = 2048; $DiskMB = 4096 }
}
$CanAsk = [bool]$Interactive -and -not [Console]::IsInputRedirected
$UseColor = -not $NoColor -and -not $Json
$IsAdm = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
  [Security.Principal.WindowsBuiltInRole]::Administrator)
$Since = (Get-Date).AddDays(-14)
$Results = New-Object System.Collections.Generic.List[object]
$script:ExitCode = 0
$script:Lvl = 'OK'
$script:Iss = @()
$script:Tmp = $null
$script:IoFile = $null

# ------------------------------------------------------------- pomocnicze ---
function Out-Line([string]$Text, [string]$Color, [switch]$NoNewline) {
  if ($UseColor -and $Color) { Write-Host $Text -ForegroundColor $Color -NoNewline:$NoNewline }
  else { Write-Host $Text -NoNewline:$NoNewline }
}
function Step([string]$Text) { Out-Line ">> $Text" 'White' }
function Note([string]$Text) { Out-Line "   $Text" 'DarkGray' }

function Rank($l) {
  switch ($l) { 'CRIT' { 4 } 'WARN' { 3 } 'OK' { 2 } 'INFO' { 1 } default { 0 } }
}
# Add-Result POZIOM PODZESPOL PODSUMOWANIE SZCZEGOLY
function Add-Result($l, $comp, $sum, $det) {
  $Results.Add([pscustomobject]@{ Component = $comp; Status = $l; Summary = $sum; Detail = $det })
  if ($l -eq 'CRIT') { $script:ExitCode = 2 }
  elseif ($l -eq 'WARN' -and $script:ExitCode -lt 1) { $script:ExitCode = 1 }
}
# Zbieranie problemow w obrebie jednego testu
function Start-Check { $script:Lvl = 'OK'; $script:Iss = @() }
function Add-Issue($l, $text) {
  if ((Rank $l) -gt (Rank $script:Lvl)) { $script:Lvl = $l }
  $script:Iss += $text
}
function Complete-Check($comp, $okSum, $det) {
  if ($script:Iss.Count) { Add-Result $script:Lvl $comp ($script:Iss -join '; ') $det }
  else { Add-Result $script:Lvl $comp $okSum $det }
}

function Get-Cim($Class, $Ns = 'root/cimv2', $Filter) {
  $p = @{ ClassName = $Class; Namespace = $Ns; ErrorAction = 'Stop' }
  if ($Filter) { $p.Filter = $Filter }
  try { Get-CimInstance @p } catch { $null }
}
function Get-Events($Filter, $Max = 1000) {
  try { @(Get-WinEvent -FilterHashtable $Filter -MaxEvents $Max -ErrorAction Stop) } catch { @() }
}
function Format-Size($bytes) {
  $b = [double]$bytes
  if ($b -ge 1TB) { '{0:N1} TB' -f ($b / 1TB) }
  elseif ($b -ge 1GB) { '{0:N0} GB' -f ($b / 1GB) }
  else { '{0:N0} MB' -f ($b / 1MB) }
}
function New-Hasher {
  try { New-Object Security.Cryptography.SHA1CryptoServiceProvider } catch { [Security.Cryptography.SHA1]::Create() }
}
function Get-HashText($hasher, [byte[]]$data, $off = 0, $len = -1) {
  if ($len -lt 0) { $len = $data.Length }
  [Convert]::ToBase64String($hasher.ComputeHash($data, $off, $len))
}
function Clear-Keys {
  try { while ([Console]::KeyAvailable) { [void][Console]::ReadKey($true) } } catch {}
}
# Ask "pytanie" -> 0 tak, 1 nie, 2 pominieto
function Ask($q) {
  Clear-Keys
  Out-Line "   ? $q [t/n, Enter = pomin]: " 'Yellow' -NoNewline
  $a = Read-Host
  if ($a -match '^[tTyY]') { return 0 }
  if ($a -match '^[nN]') { return 1 }
  return 2
}
function Short([string]$s, $n = 160) {
  $s = ($s -replace '\s+', ' ').Trim()
  if ($s.Length -gt $n) { $s.Substring(0, $n) + '...' } else { $s }
}
# Nie pozwol usnac komputerowi w trakcie testow
function Set-Awake($on) {
  try {
    if (-not ('HwTest.Power' -as [type])) {
      Add-Type -Namespace HwTest -Name Power -ErrorAction Stop -MemberDefinition `
        '[DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint esFlags);'
    }
    # ES_CONTINUOUS | ES_SYSTEM_REQUIRED | ES_DISPLAY_REQUIRED
    $fl = if ($on) { [uint32]2147483651 } else { [uint32]2147483648 }
    [void][HwTest.Power]::SetThreadExecutionState($fl)
  } catch {}
}
function Fill-Block([byte[]]$b, [byte]$v) {
  $b[0] = $v; $len = 1
  while ($len -lt $b.Length) {
    $c = [math]::Min($len, $b.Length - $len)
    [Buffer]::BlockCopy($b, 0, $b, $len, $c)
    $len += $c
  }
}

# ======================================================== WYKRYWANIE SPRZETU =
function Get-SystemInfo {
  Step 'Wykrywanie sprzetu'
  $cs = Get-Cim Win32_ComputerSystem
  $os = Get-Cim Win32_OperatingSystem
  $cpu = @(Get-Cim Win32_Processor)
  $bios = Get-Cim Win32_BIOS
  $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue
  $script:Os = $os
  $script:Model = ('{0} {1}' -f $cs.Manufacturer, $cs.Model).Trim()
  $ver = if ($cv.DisplayVersion) { $cv.DisplayVersion } else { $cv.ReleaseId }
  $script:OsName = ('{0} {1} (build {2}.{3})' -f $os.Caption, $ver, $cv.CurrentBuild, $cv.UBR) -replace '\s+', ' '
  $script:CpuModel = if ($cpu) { ($cpu[0].Name -replace '\s+', ' ').Trim() } else { '?' }
  $script:Threads = [Environment]::ProcessorCount
  $cores = ($cpu | Measure-Object -Property NumberOfCores -Sum).Sum
  $script:IsVM = $script:Model -match 'Virtual|VMware|KVM|QEMU|Xen|Parallels|innotek|HVM domU'
  $bd = if ($bios.ReleaseDate) { $bios.ReleaseDate.ToString('yyyy-MM-dd') } else { '?' }
  $vm = if ($script:IsVM) { '; maszyna wirtualna' } else { '' }
  Add-Result 'INFO' 'Komputer' $script:Model ('{0}; CPU: {1} ({2} rdzeni / {3} watkow); RAM: {4}; BIOS {5} ({6}){7}' -f `
      $script:OsName, $script:CpuModel, $cores, $script:Threads, (Format-Size $cs.TotalPhysicalMemory),
      $bios.SMBIOSBIOSVersion, $bd, $vm)
}

# ============================================================ STAN SYSTEMU ==
function Test-System {
  Step 'Stan systemu'
  Start-Check
  $det = @()
  $os = $script:Os
  if ($os.LastBootUpTime) {
    $up = (Get-Date) - $os.LastBootUpTime
    $det += 'czas pracy {0} d {1} h' -f [int][math]::Floor($up.TotalDays), $up.Hours
  }
  $rb = @()
  if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') { $rb += 'Windows Update' }
  if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') { $rb += 'skladniki systemu' }
  if ($rb) { Add-Issue 'WARN' ('wymagany restart ({0})' -f ($rb -join ', ')) }

  # Historia Windows Update (bez codziennych sygnatur Defendera)
  $srch = $null
  try {
    $sess = New-Object -ComObject Microsoft.Update.Session
    $srch = $sess.CreateUpdateSearcher()
    $cnt = $srch.GetTotalHistoryCount()
    if ($cnt -gt 0) {
      $hist = @($srch.QueryHistory(0, [math]::Min($cnt, 300)) |
          Where-Object { $_.Title -and $_.Title -notmatch 'KB2267602|KB4052623|KB915597' })
      $done = @($hist | Where-Object { $_.ResultCode -eq 2 -or $_.ResultCode -eq 3 } | Sort-Object Date -Descending)
      if ($done) {
        $age = [int][math]::Floor(((Get-Date).ToUniversalTime() - $done[0].Date).TotalDays)
        $det += "ostatnia aktualizacja $age dni temu"
        if ($age -gt 60) { Add-Issue 'WARN' "brak aktualizacji systemu od $age dni" }
      }
      $lim = (Get-Date).ToUniversalTime().AddDays(-30)
      $failed = @($hist | Where-Object { $_.ResultCode -eq 4 -and $_.Date -gt $lim })
      if ($failed.Count -ge 3) { Add-Issue 'WARN' "nieudane instalacje aktualizacji (30 dni): $($failed.Count)" }
    }
  } catch { $det += 'historia Windows Update niedostepna' }

  if ($TestMode -eq 'full' -and $srch) {
    Note 'Szukanie oczekujacych aktualizacji (do kilku minut)...'
    try {
      $n = $srch.Search('IsInstalled=0 and IsHidden=0 and BrowseOnly=0').Updates.Count
      if ($n -gt 0) { Add-Issue 'WARN' "oczekujace aktualizacje: $n" } else { $det += 'brak oczekujacych aktualizacji' }
    } catch { $det += 'nie udalo sie sprawdzic oczekujacych aktualizacji' }
  }

  $lic = @(Get-Cim SoftwareLicensingProduct -Filter "ApplicationID='55c92734-d682-4d71-983e-d6ec3f16059f' AND PartialProductKey IS NOT NULL")
  if ($lic) {
    if ($lic | Where-Object { $_.LicenseStatus -eq 1 }) { $det += 'Windows aktywowany' }
    else { Add-Issue 'WARN' 'Windows nieaktywowany' }
  }
  Complete-Check 'System' 'aktualny, bez oczekujacego restartu' ($det -join '; ')
}

# ========================================================== ZABEZPIECZENIA ==
function Test-Security {
  Step 'Zabezpieczenia'
  Start-Check
  $det = @()
  $mp = $null
  try { $mp = Get-MpComputerStatus -ErrorAction Stop } catch {}
  if ($mp -and $mp.AMServiceEnabled -and $mp.AntivirusEnabled) {
    $det += "Microsoft Defender (sygnatury sprzed $($mp.AntivirusSignatureAge) dni)"
    if (-not $mp.RealTimeProtectionEnabled) { Add-Issue 'WARN' 'Defender: ochrona w czasie rzeczywistym wylaczona' }
    if ($mp.AntivirusSignatureAge -gt 7) { Add-Issue 'WARN' "Defender: sygnatury sprzed $($mp.AntivirusSignatureAge) dni" }
    $thr = @(Get-MpThreatDetection -ErrorAction SilentlyContinue | Where-Object { $_.InitialDetectionTime -gt $Since })
    if ($thr.Count) { Add-Issue 'WARN' "Defender: wykryte zagrozenia (14 dni): $($thr.Count)" }
  } else {
    $av = @(Get-Cim AntiVirusProduct 'root/SecurityCenter2')
    if ($av) { $det += 'antywirus: ' + (($av | ForEach-Object { $_.displayName } | Select-Object -Unique) -join ', ') }
    else { Add-Issue 'WARN' 'nie wykryto aktywnego antywirusa' }
  }
  $off = @(Get-NetFirewallProfile -ErrorAction SilentlyContinue | Where-Object { "$($_.Enabled)" -eq 'False' })
  if ($off) { Add-Issue 'WARN' ('zapora wylaczona: ' + (($off | ForEach-Object { $_.Name }) -join ', ')) }
  Complete-Check 'Zabezpieczenia' 'antywirus i zapora wlaczone' ($det -join '; ')
}

# ================================================================= BATERIA ===
function Test-Battery {
  Step 'Bateria'
  $bats = @(Get-Cim Win32_Battery)
  if (-not $bats) { Add-Result 'SKIP' 'Bateria' 'brak baterii' ''; return }
  Start-Check
  $det = @()
  $xf = Join-Path $script:Tmp 'battery.xml'
  & powercfg.exe /batteryreport /xml /output "$xf" 2>&1 | Out-Null
  $rep = $null
  try { [xml]$rep = Get-Content -LiteralPath $xf -Raw -ErrorAction Stop } catch {}
  if ($rep) {
    foreach ($b in @($rep.BatteryReport.Batteries.Battery)) {
      if (-not $b) { continue }
      $design = [double]$b.DesignCapacity
      $fullc = [double]$b.FullChargeCapacity
      if ($design -gt 0 -and $fullc -gt 0) {
        $hp = [math]::Round($fullc / $design * 100)
        $det += "kondycja $hp% ($fullc z $design mWh)"
        if ($hp -lt 50) { Add-Issue 'CRIT' "kondycja baterii $hp% - do wymiany" }
        elseif ($hp -lt 70) { Add-Issue 'WARN' "kondycja baterii $hp%" }
      }
      $cyc = 0
      if ([int]::TryParse("$($b.CycleCount)", [ref]$cyc) -and $cyc -gt 0) {
        $det += "cykli $cyc"
        if ($cyc -gt 1000) { Add-Issue 'WARN' "duzo cykli ladowania: $cyc" }
      }
    }
  } else { $det += 'raport powercfg niedostepny' }
  $b0 = $bats[0]
  $det += "naladowanie $($b0.EstimatedChargeRemaining)%"
  $det += $(if ($b0.BatteryStatus -in 2, 3, 6, 7, 8, 9) { 'zasilacz podlaczony' } else { 'praca na baterii' })
  if ($b0.Status -and $b0.Status -ne 'OK') { Add-Issue 'WARN' "stan baterii: $($b0.Status)" }
  Complete-Check 'Bateria' 'bateria sprawna' ($det -join '; ')
}

# ===================================================================== CPU ===
# Strefy termiczne ACPI (wymaga administratora, nie na kazdym sprzecie)
function Get-CpuTemp {
  $t = @(Get-Cim MSAcpi_ThermalZoneTemperature 'root/wmi' | ForEach-Object {
      [math]::Round($_.CurrentTemperature / 10 - 273.15) } | Where-Object { $_ -gt 0 -and $_ -lt 125 })
  if ($t) { ($t | Measure-Object -Maximum).Maximum } else { $null }
}

function Test-Cpu {
  Step "Procesor: obciazenie $($script:Threads) watkow przez $CpuSecs s"
  Start-Check
  $det = @()
  $worker = {
    param($buf, $ref, $half, $end)
    try { $sha = New-Object Security.Cryptography.SHA256Managed }
    catch { $sha = New-Object Security.Cryptography.SHA256CryptoServiceProvider }
    $n1 = 0; $n2 = 0; $bad = 0
    while ($true) {
      $now = [DateTime]::UtcNow.Ticks
      if ($now -ge $end) { break }
      if ([Convert]::ToBase64String($sha.ComputeHash($buf)) -ne $ref) { $bad++ }
      if ($now -lt $half) { $n1++ } else { $n2++ }
    }
    [pscustomobject]@{ N1 = $n1; N2 = $n2; Bad = $bad }
  }
  $buf = New-Object byte[] 262144
  (New-Object Random 42).NextBytes($buf)
  try { $sha = New-Object Security.Cryptography.SHA256Managed }
  catch { $sha = New-Object Security.Cryptography.SHA256CryptoServiceProvider }
  $ref = [Convert]::ToBase64String($sha.ComputeHash($buf))
  $t0 = Get-CpuTemp

  $start = [DateTime]::UtcNow.Ticks
  $end = $start + [long]$CpuSecs * 10000000
  $half = $start + [long]$CpuSecs * 5000000
  $pool = [runspacefactory]::CreateRunspacePool(1, $script:Threads)
  $pool.Open()
  $jobs = @()
  $perf = @(); $load = @()
  $n1 = 0; $n2 = 0; $bad = 0
  try {
    for ($k = 0; $k -lt $script:Threads; $k++) {
      $ps = [powershell]::Create()
      $ps.RunspacePool = $pool
      [void]$ps.AddScript($worker).AddArgument($buf).AddArgument($ref).AddArgument($half).AddArgument($end)
      $jobs += [pscustomobject]@{ PS = $ps; H = $ps.BeginInvoke() }
    }
    while (@($jobs | Where-Object { -not $_.H.IsCompleted }).Count) {
      $left = [math]::Max(0, [int](($end - [DateTime]::UtcNow.Ticks) / 10000000))
      Write-Host ("`r   pozostalo {0,3} s " -f $left) -NoNewline
      # Pomiar po rozgrzaniu (3 s): obciazenie i czestotliwosc wzgledem nominalnej
      if ([DateTime]::UtcNow.Ticks -gt $start + 30000000) {
        $pf = Get-Cim Win32_PerfFormattedData_Counters_ProcessorInformation -Filter "Name='_Total'"
        if ($pf) { $perf += [double]$pf.PercentProcessorPerformance; $load += [double]$pf.PercentProcessorTime }
      }
      Start-Sleep -Milliseconds 1000
    }
    Write-Host ("`r{0,30}`r" -f '') -NoNewline
    foreach ($j in $jobs) {
      foreach ($r in $j.PS.EndInvoke($j.H)) { $n1 += $r.N1; $n2 += $r.N2; $bad += $r.Bad }
    }
  } finally {
    foreach ($j in $jobs) { $j.PS.Dispose() }
    $pool.Close(); $pool.Dispose()
  }

  $total = $n1 + $n2
  $det += '{0:N0} obliczen SHA-256' -f $total
  if ($bad -gt 0) { Add-Issue 'CRIT' "bledne wyniki obliczen: $bad - niestabilny procesor, RAM lub zasilanie" }
  if ($total -eq 0) { Add-Issue 'WARN' 'test nie wykonal zadnych obliczen' }
  if ($n1 -gt 0 -and -not $script:IsVM) {
    $drop = [math]::Round(($n1 - $n2) / $n1 * 100)
    $det += 'zmiana wydajnosci w 2. polowie: {0:+0;-0;0}%' -f (-$drop)
    if ($drop -ge 30) { Add-Issue 'WARN' "wydajnosc spada pod obciazeniem o $drop% (przegrzewanie?)" }
  }
  if ($perf.Count) {
    $pAvg = [math]::Round(($perf | Measure-Object -Average).Average)
    $lAvg = [math]::Round(($load | Measure-Object -Average).Average)
    $det += "obciazenie $lAvg%, czestotliwosc $pAvg% nominalnej"
    if (-not $script:IsVM -and $pAvg -lt 70) {
      Add-Issue 'WARN' "procesor zwalnia pod obciazeniem do $pAvg% nominalnej czestotliwosci (przegrzewanie lub tryb oszczedzania energii)"
    }
  }
  $t1 = Get-CpuTemp
  if ($t1) {
    $det += "strefa termiczna $t0 -> $t1 C"
    if ($t1 -ge 95) { Add-Issue 'WARN' "wysoka temperatura: $t1 C" }
  }
  Complete-Check 'CPU' ("sprawny, $($script:Threads) watkow bez bledow") ($det -join '; ')
}

# ===================================================================== RAM ===
function Test-Ram {
  Step 'Pamiec RAM'
  Start-Check
  $det = @()
  $os = Get-Cim Win32_OperatingSystem
  $totKB = [double]$os.TotalVisibleMemorySize
  $freeKB = [double]$os.FreePhysicalMemory
  if ($totKB -gt 0) {
    $used = [math]::Round((1 - $freeKB / $totKB) * 100)
    $det += 'zajete {0}% z {1}' -f $used, (Format-Size ($totKB * 1KB))
    if ($used -ge 95) { Add-Issue 'WARN' "pamiec prawie pelna ($used%)" }
    if ([double]$os.TotalVirtualMemorySize -gt 0) {
      $commit = [math]::Round((1 - [double]$os.FreeVirtualMemory / [double]$os.TotalVirtualMemorySize) * 100)
      if ($commit -ge 90) { Add-Issue 'WARN' "pamiec zadeklarowana (commit) $commit% - za maly plik stronicowania lub wyciek pamieci" }
    }
  }
  $mods = @(Get-Cim Win32_PhysicalMemory)
  if ($mods) {
    $det += 'moduly: ' + (($mods | ForEach-Object {
          $spd = if ($_.ConfiguredClockSpeed) { $_.ConfiguredClockSpeed } else { $_.Speed }
          $mf = "$($_.Manufacturer)".Trim()
          if ($mf -match '^(Unknown|Undefined|0+)?$') { $mf = '' } else { $mf = " $mf" }
          '{0} {1} MT/s{2}' -f (Format-Size $_.Capacity), $spd, $mf }) -join ', ')
  }

  $chunk = 64MB
  $seg = 1MB
  $sizeMB = [int][math]::Min($RamMB, [math]::Floor($freeKB / 1024 / 2))
  $sizeMB -= $sizeMB % 64
  if ($sizeMB -lt 64) {
    $det += 'za malo wolnej pamieci na test wzorcow'
  } else {
    Note "test wzorcow: $sizeMB MB"
    $arrs = New-Object System.Collections.Generic.List[byte[]]
    try { for ($k = 0; $k -lt $sizeMB / 64; $k++) { $arrs.Add((New-Object byte[] $chunk)) } } catch {}
    $block = New-Object byte[] $seg
    $hs = New-Hasher
    $errs = 0
    $pats = @(0x00, 0xFF, 0x55, 0xAA, 0x33, 0xCC, 0x0F, 0xF0, -1)   # -1 = dane losowe
    $pn = 0
    foreach ($p in $pats) {
      $pn++
      Write-Host ("`r   wzorzec {0}/{1} " -f $pn, $pats.Count) -NoNewline
      if ($p -lt 0) { (New-Object Random 7).NextBytes($block) } else { Fill-Block $block ([byte]$p) }
      $exp = Get-HashText $hs $block
      foreach ($arr in $arrs) {
        for ($o = 0; $o -lt $chunk; $o += $seg) { [Buffer]::BlockCopy($block, 0, $arr, $o, $seg) }
      }
      foreach ($arr in $arrs) {
        for ($o = 0; $o -lt $chunk; $o += $seg) { if ((Get-HashText $hs $arr $o $seg) -ne $exp) { $errs++ } }
      }
    }
    Write-Host ("`r{0,30}`r" -f '') -NoNewline
    $tested = $arrs.Count * 64
    $arrs.Clear(); $arrs = $null
    [GC]::Collect()
    $det += "test $($pats.Count) wzorcow na $tested MB"
    if ($errs) { Add-Issue 'CRIT' "bledy pamieci: $errs blokow 1 MB niezgodnych ze wzorcem" }
  }
  Complete-Check 'RAM' 'pamiec sprawna' ($det -join '; ')
}

# =================================================================== DYSKI ===
function Test-Storage {
  Step 'Dyski'
  $disks = @(Get-PhysicalDisk -ErrorAction SilentlyContinue | Sort-Object { [int]$_.DeviceId })
  if (-not $disks) { Add-Result 'SKIP' 'Dyski' 'brak danych o dyskach (Get-PhysicalDisk)' '' }
  foreach ($d in $disks) {
    Start-Check
    $det = @(('{0}, {1}, {2}, {3}' -f ($d.FriendlyName -replace '\s+', ' ').Trim(), $d.MediaType, $d.BusType, (Format-Size $d.Size)))
    $hs = "$($d.HealthStatus)"
    $ops = (@($d.OperationalStatus) | ForEach-Object { "$_" }) -join ', '
    if ($hs -eq 'Unhealthy' -or $ops -match 'Predictive') { Add-Issue 'CRIT' "dysk zglasza awarie ($hs, $ops) - zrob kopie danych" }
    elseif ($hs -eq 'Warning') { Add-Issue 'WARN' 'stan dysku: Warning' }
    elseif ($ops -and $ops -ne 'OK') { Add-Issue 'WARN' "status: $ops" }
    if ($IsAdm) {
      $rc = $d | Get-StorageReliabilityCounter -ErrorAction SilentlyContinue
      if ($rc) {
        if ($null -ne $rc.Wear) {
          $det += "zuzycie $($rc.Wear)%"
          if ($rc.Wear -ge 90) { Add-Issue 'CRIT' "zuzycie SSD $($rc.Wear)%" }
          elseif ($rc.Wear -ge 70) { Add-Issue 'WARN' "zuzycie SSD $($rc.Wear)%" }
        }
        if ($rc.Temperature) {
          $det += "$($rc.Temperature) C"
          if ($rc.Temperature -ge 70) { Add-Issue 'WARN' "temperatura dysku $($rc.Temperature) C" }
        }
        $ue = [int64]$rc.ReadErrorsUncorrected + [int64]$rc.WriteErrorsUncorrected
        if ($ue -gt 0) { Add-Issue 'WARN' "nienaprawione bledy odczytu/zapisu: $ue" }
        if ($rc.PowerOnHours) { $det += "$($rc.PowerOnHours) h pracy" }
      }
    } else { $det += 'liczniki SMART: wymagany administrator' }
    Complete-Check "Dysk $($d.DeviceId)" 'sprawny' ($det -join '; ')
  }
  $pred = @(Get-Cim MSStorageDriver_FailurePredictStatus 'root/wmi' | Where-Object { $_.PredictFailure })
  if ($pred) { Add-Result 'CRIT' 'SMART' 'dysk przewiduje awarie - zrob kopie danych' (($pred | ForEach-Object { $_.InstanceName }) -join ', ') }

  Start-Check
  $det = @()
  $sysL = $env:SystemDrive.TrimEnd(':')
  $vols = @(Get-Volume -ErrorAction SilentlyContinue |
      Where-Object { $_.DriveLetter -and "$($_.DriveType)" -eq 'Fixed' -and $_.Size -gt 0 } | Sort-Object DriveLetter)
  foreach ($v in $vols) {
    $l = "$($v.DriveLetter)"
    $pct = [math]::Round($v.SizeRemaining / $v.Size * 100)
    $det += '{0}: {1} wolne z {2}' -f $l, (Format-Size $v.SizeRemaining), (Format-Size $v.Size)
    $isSys = $l -eq $sysL
    if ($pct -lt 5 -or ($isSys -and $v.SizeRemaining -lt 5GB)) { Add-Issue 'CRIT' "brak miejsca na ${l}: ($pct% wolne)" }
    elseif ($pct -lt 10 -or ($isSys -and $v.SizeRemaining -lt 15GB)) { Add-Issue 'WARN' "malo miejsca na ${l}: ($pct% wolne)" }
    if ($v.HealthStatus -and "$($v.HealthStatus)" -ne 'Healthy') {
      Add-Issue 'WARN' "wolumin ${l}: $($v.HealthStatus) (uruchom chkdsk ${l}: /scan)"
    }
  }
  if ($vols) { Complete-Check 'Miejsce' 'wystarczajaco wolnego miejsca' ($det -join '; ') }
}

function Test-DiskIo {
  $dir = $env:TEMP
  $mb = $DiskMB
  $drv = Get-PSDrive -Name $dir.Substring(0, 1) -ErrorAction SilentlyContinue
  if ($drv -and $drv.Free -lt $mb * 1MB * 3) { $mb = [int][math]::Floor($drv.Free / 1MB / 4); $mb -= $mb % 4 }
  if ($mb -lt 64) { Add-Result 'SKIP' 'Dysk I/O' 'za malo miejsca na test zapisu' ''; return }
  Step "Dysk: zapis i odczyt $mb MB z weryfikacja"
  $script:IoFile = Join-Path $dir ('win_hwtest_io.{0}.tmp' -f $PID)
  $blk = 4MB
  $n = $mb / 4
  $buf = New-Object byte[] $blk
  (New-Object Random 99).NextBytes($buf)
  $rd = New-Object byte[] $blk
  $hs = New-Hasher
  $errs = 0
  try {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    # WriteThrough: dane ida na dysk, nie zostaja w buforze zapisu systemu
    $fs = [IO.FileStream]::new($script:IoFile, [IO.FileMode]::Create, [IO.FileAccess]::Write, [IO.FileShare]::None, 4096,
      [IO.FileOptions]::WriteThrough)
    try {
      for ($k = 0; $k -lt $n; $k++) {
        # numer bloku na poczatku - wykrywa bloki zapisane w zlym miejscu
        [Array]::Copy([BitConverter]::GetBytes([long]$k), 0, $buf, 0, 8)
        $fs.Write($buf, 0, $blk)
      }
      $fs.Flush($true)
    } finally { $fs.Dispose() }
    $wsec = $sw.Elapsed.TotalSeconds

    $fs = [IO.FileStream]::new($script:IoFile, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::None, 4096,
      [IO.FileOptions]::SequentialScan)
    try {
      for ($k = 0; $k -lt $n; $k++) {
        $got = 0
        while ($got -lt $blk) { $r = $fs.Read($rd, $got, $blk - $got); if ($r -le 0) { break }; $got += $r }
        [Array]::Copy([BitConverter]::GetBytes([long]$k), 0, $buf, 0, 8)
        if ($got -ne $blk -or (Get-HashText $hs $rd) -ne (Get-HashText $hs $buf)) { $errs++ }
      }
    } finally { $fs.Dispose() }

    Start-Check
    $wspd = [math]::Round($mb / [math]::Max($wsec, 0.001))
    $det = "zapis $wspd MB/s (z pominieciem bufora), plik w $dir"
    if ($errs) { Add-Issue 'CRIT' "bledy danych: $errs z $n blokow 4 MB odczytano inaczej niz zapisano" }
    if ($wspd -lt 20) { Add-Issue 'WARN' "bardzo wolny zapis: $wspd MB/s" }
    Complete-Check 'Dysk I/O' "zapis i odczyt $mb MB bez bledow" $det
  } catch {
    Add-Result 'WARN' 'Dysk I/O' "blad testu: $($_.Exception.Message)" ''
  } finally {
    Remove-Item -LiteralPath $script:IoFile -Force -ErrorAction SilentlyContinue
  }
}

# =============================================================== GPU / EKRAN =
function Test-Gpu {
  Step 'Karta graficzna i ekrany'
  Start-Check
  $det = @()
  $gpus = @(Get-Cim Win32_VideoController)
  foreach ($g in $gpus) {
    $dd = if ($g.DriverDate) { $g.DriverDate.ToString('yyyy-MM-dd') } else { '?' }
    $s = '{0} (sterownik {1} z {2})' -f $g.Name, $g.DriverVersion, $dd
    if ($g.CurrentHorizontalResolution) {
      $s += ', {0}x{1} {2} Hz' -f $g.CurrentHorizontalResolution, $g.CurrentVerticalResolution, $g.CurrentRefreshRate
    }
    $det += $s
    if (-not $script:IsVM -and $g.Name -match 'Basic Display|Basic Render|Standard VGA') {
      Add-Issue 'WARN' "brak sterownika grafiki ($($g.Name))"
    }
    if ($g.ConfigManagerErrorCode) { Add-Issue 'WARN' "$($g.Name): blad urzadzenia (kod $($g.ConfigManagerErrorCode))" }
  }
  if (-not $gpus) { Add-Issue 'WARN' 'nie wykryto karty graficznej' }
  try {
    Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop
    $det += "ekrany: $(@([Windows.Forms.Screen]::AllScreens).Count)"
  } catch {}
  $tdr = @(Get-Events @{ LogName = 'System'; ProviderName = 'Display'; Id = 4101; StartTime = $Since }).Count
  if ($tdr) { Add-Issue 'WARN' "resety sterownika grafiki (14 dni): $tdr" }
  Complete-Check 'GPU/ekran' (($gpus | ForEach-Object { $_.Name }) -join ', ') ($det -join '; ')
  if ($CanAsk) { Test-DisplayInteractive }
}

function Test-DisplayInteractive {
  if ((Ask 'Test martwych pikseli? (pelny ekran, kolejny kolor: klik lub spacja, Esc konczy)') -ne 0) { return }
  try {
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing -ErrorAction Stop
    $colors = @('Black', 'White', 'Red', 'Lime', 'Blue')
    $script:ci = 0
    $f = New-Object Windows.Forms.Form
    $f.FormBorderStyle = 'None'
    $f.WindowState = 'Maximized'
    $f.TopMost = $true
    $f.KeyPreview = $true
    $f.BackColor = [Drawing.Color]::FromName($colors[0])
    $next = {
      $script:ci++
      if ($script:ci -ge $colors.Count) { $f.Close() } else { $f.BackColor = [Drawing.Color]::FromName($colors[$script:ci]) }
    }
    $f.Add_KeyDown({ if ($_.KeyCode -eq 'Escape') { $f.Close() } else { & $next } })
    $f.Add_MouseClick({ & $next })
    $f.Add_Shown({ $f.Activate(); [Windows.Forms.Cursor]::Hide() })
    [void]$f.ShowDialog()
    [Windows.Forms.Cursor]::Show()
    $f.Dispose()
  } catch { Add-Result 'SKIP' 'Ekran' 'nie udalo sie otworzyc okna testu' ''; return }
  $a = Ask 'Czy byly widoczne martwe/jasne piksele albo przebarwienia?'
  if ($a -eq 0) { Add-Result 'WARN' 'Ekran' 'uzytkownik zglosil wadliwe piksele' '' }
  elseif ($a -eq 1) { Add-Result 'OK' 'Ekran' 'brak martwych pikseli (test wzrokowy)' '' }
  else { Add-Result 'SKIP' 'Ekran' 'test pikseli pominiety' '' }
}

# =================================================================== AUDIO ===
# Ton 440 Hz w jednym kanale (WAV w pamieci)
function New-Wav($side) {
  $rate = 44100
  $n = [int]($rate * 0.8)
  $ms = New-Object IO.MemoryStream
  $w = New-Object IO.BinaryWriter($ms)
  $ascii = [Text.Encoding]::ASCII
  $w.Write($ascii.GetBytes('RIFF')); $w.Write([int](36 + $n * 4)); $w.Write($ascii.GetBytes('WAVEfmt '))
  $w.Write([int]16); $w.Write([int16]1); $w.Write([int16]2); $w.Write([int]$rate); $w.Write([int]($rate * 4))
  $w.Write([int16]4); $w.Write([int16]16); $w.Write($ascii.GetBytes('data')); $w.Write([int]($n * 4))
  $zero = [int16]0
  for ($k = 0; $k -lt $n; $k++) {
    $amp = [math]::Min(1.0, [math]::Min($k, $n - $k) / 2000.0)
    $s = [int16](12000 * $amp * [math]::Sin(2 * [math]::PI * 440 * $k / $rate))
    if ($side -eq 'L') { $w.Write($s); $w.Write($zero) } else { $w.Write($zero); $w.Write($s) }
  }
  $w.Flush()
  $ms.Position = 0
  $ms
}

function Test-Audio {
  Step 'Dzwiek'
  Start-Check
  $det = @()
  $svc = Get-Service -Name Audiosrv -ErrorAction SilentlyContinue
  if (-not $svc -or "$($svc.Status)" -ne 'Running') { Add-Issue 'CRIT' 'usluga Windows Audio nie dziala' }
  $snd = @(Get-Cim Win32_SoundDevice)
  if (-not $snd) { Add-Issue 'WARN' 'brak karty dzwiekowej' }
  foreach ($s in $snd) {
    if ($s.ConfigManagerErrorCode) { Add-Issue 'WARN' "$($s.Name): blad urzadzenia (kod $($s.ConfigManagerErrorCode))" }
  }
  if ($snd) { $det += ($snd | ForEach-Object { $_.Name }) -join ', ' }
  $ep = @(Get-PnpDevice -Class AudioEndpoint -PresentOnly -ErrorAction SilentlyContinue)
  if ($ep) { $det += "wejscia/wyjscia audio: $($ep.Count)" }
  $bad = @($ep | Where-Object { "$($_.Status)" -eq 'Error' })
  if ($bad) { Add-Issue 'WARN' ('bledne wejscia/wyjscia audio: ' + (($bad | ForEach-Object { $_.FriendlyName }) -join ', ')) }
  $mic = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\microphone' -ErrorAction SilentlyContinue).Value
  if ($mic -eq 'Deny') { Add-Issue 'WARN' 'dostep do mikrofonu wylaczony w ustawieniach prywatnosci' }
  Complete-Check 'Audio' 'karta dzwiekowa i usluga audio dzialaja' ($det -join '; ')

  if (-not $CanAsk -or -not $snd) { return }
  if ((Ask 'Test glosnikow? (dzwiek w lewym, potem w prawym kanale - ustaw glosnosc)') -ne 0) { return }
  $miss = @(); $skip = 0
  foreach ($side in 'L', 'R') {
    $nm = if ($side -eq 'L') { 'lewym' } else { 'prawym' }
    try {
      $pl = New-Object Media.SoundPlayer (New-Wav $side)
      $pl.PlaySync(); Start-Sleep -Milliseconds 300; $pl.PlaySync()
    } catch { Add-Result 'WARN' 'Glosniki' "nie udalo sie odtworzyc dzwieku: $($_.Exception.Message)" ''; return }
    $a = Ask "Czy dzwiek byl slychac w $nm glosniku?"
    if ($a -eq 1) { $miss += $nm } elseif ($a -eq 2) { $skip++ }
  }
  if ($miss) { Add-Result 'WARN' 'Glosniki' ("brak dzwieku w kanale: " + ($miss -join ', ')) 'sprawdz glosnosc, wybrane wyjscie i balans' }
  elseif ($skip) { Add-Result 'SKIP' 'Glosniki' 'test pominiety' '' }
  else { Add-Result 'OK' 'Glosniki' 'lewy i prawy kanal dzialaja' '' }
}

# ================================================================== KAMERA ===
function Test-Camera {
  Step 'Kamera'
  $cams = @(Get-PnpDevice -Class Camera -PresentOnly -ErrorAction SilentlyContinue) +
  @(Get-PnpDevice -Class Image -PresentOnly -ErrorAction SilentlyContinue | Where-Object { $_.FriendlyName -notmatch 'scan|print|WIA' })
  $cams = @($cams | Where-Object { $_ })
  if (-not $cams) { Add-Result 'SKIP' 'Kamera' 'nie wykryto kamery' ''; return }
  Start-Check
  $bad = @($cams | Where-Object { "$($_.Status)" -eq 'Error' })
  if ($bad) { Add-Issue 'WARN' ('kamera z bledem: ' + (($bad | ForEach-Object { $_.FriendlyName }) -join ', ')) }
  $cam = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\webcam' -ErrorAction SilentlyContinue).Value
  if ($cam -eq 'Deny') { Add-Issue 'WARN' 'dostep do kamery wylaczony w ustawieniach prywatnosci' }
  Complete-Check 'Kamera' 'kamera wykryta, sterownik dziala' (($cams | ForEach-Object { $_.FriendlyName }) -join ', ')

  if (-not $CanAsk) { return }
  if ((Ask 'Otworzyc aplikacje Aparat? (po sprawdzeniu obrazu wroc do tego okna)') -ne 0) { return }
  try { Start-Process 'microsoft.windows.camera:' -ErrorAction Stop } catch {
    Add-Result 'SKIP' 'Obraz kamery' 'nie udalo sie otworzyc aplikacji Aparat' ''; return
  }
  $a = Ask 'Czy obraz z kamery byl poprawny?'
  Get-Process -Name WindowsCamera -ErrorAction SilentlyContinue | Stop-Process -ErrorAction SilentlyContinue
  if ($a -eq 0) { Add-Result 'OK' 'Obraz kamery' 'obraz poprawny (test wzrokowy)' '' }
  elseif ($a -eq 1) { Add-Result 'WARN' 'Obraz kamery' 'uzytkownik zglosil problem z obrazem' '' }
  else { Add-Result 'SKIP' 'Obraz kamery' 'test pominiety' '' }
}

# ====================================================== KLAWIATURA / MYSZ ====
function Test-Input {
  Step 'Klawiatura i mysz/gladzik'
  Start-Check
  $kb = @(Get-PnpDevice -Class Keyboard -PresentOnly -ErrorAction SilentlyContinue)
  $ms = @(Get-PnpDevice -Class Mouse -PresentOnly -ErrorAction SilentlyContinue)
  $bad = @(@($kb) + @($ms) | Where-Object { $_ -and "$($_.Status)" -eq 'Error' })
  if ($bad) { Add-Issue 'WARN' ('urzadzenia z bledem: ' + (($bad | ForEach-Object { $_.FriendlyName }) -join ', ')) }
  if (-not $ms) { Add-Issue 'WARN' 'nie wykryto myszy ani gladzika' }
  Complete-Check 'Klawiatura' 'klawiatura i mysz/gladzik wykryte' "klawiatury: $($kb.Count) (Flipper tez sie liczy), mysz/gladzik: $($ms.Count)"

  if (-not $CanAsk) { return }
  if ((Ask 'Test klawiatury? (nacisnij kazda litere A-Z i cyfre 0-9, Esc konczy)') -ne 0) { return }
  $left = New-Object System.Collections.Generic.List[char]
  foreach ($c in 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789'.ToCharArray()) { $left.Add($c) }
  Clear-Keys
  while ($left.Count) {
    Write-Host ("`r   pozostale: {0,-36}" -f (-join $left)) -NoNewline
    $k = [Console]::ReadKey($true)
    if ($k.Key -eq [ConsoleKey]::Escape) { break }
    [void]$left.Remove([char]::ToUpperInvariant($k.KeyChar))
  }
  Write-Host ''
  if ($left.Count) { Add-Result 'WARN' 'Klawisze' "nie zarejestrowano (lub pominieto): $(-join $left)" '' }
  else { Add-Result 'OK' 'Klawisze' 'wszystkie litery i cyfry dzialaja' '' }
}

# =============================================================== BLUETOOTH ===
function Test-Bluetooth {
  $bt = @(Get-PnpDevice -Class Bluetooth -PresentOnly -ErrorAction SilentlyContinue)
  if (-not $bt) { Add-Result 'SKIP' 'Bluetooth' 'brak adaptera Bluetooth' ''; return }
  Step 'Bluetooth'
  Start-Check
  $svc = Get-Service -Name bthserv -ErrorAction SilentlyContinue
  if ($svc -and "$($svc.Status)" -ne 'Running') { Add-Issue 'WARN' 'usluga Bluetooth nie dziala' }
  $bad = @($bt | Where-Object { "$($_.Status)" -eq 'Error' })
  if ($bad) { Add-Issue 'WARN' ('bledy: ' + (($bad | ForEach-Object { $_.FriendlyName }) -join ', ')) }
  Complete-Check 'Bluetooth' 'adapter dziala' "urzadzen Bluetooth: $($bt.Count)"
}

# =================================================================== WI-FI ===
function Test-Wifi {
  $wl = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue |
      Where-Object { "$($_.PhysicalMediaType)" -match '802\.11' -or $_.NdisPhysicalMedium -eq 9 })
  if (-not $wl) { Add-Result 'SKIP' 'Wi-Fi' 'brak karty Wi-Fi' ''; return }
  Step 'Wi-Fi'
  Start-Check
  $w = $wl[0]
  $det = @($w.InterfaceDescription)
  if ("$($w.Status)" -eq 'Disabled') { Add-Issue 'WARN' 'karta Wi-Fi wylaczona' }
  $out = @(& netsh.exe wlan show interfaces 2>$null)
  $ssid = $null; $sig = $null
  foreach ($l in $out) {
    if (-not $ssid -and $l -match '^\s+SSID\s+:\s*(.+)$') { $ssid = $Matches[1].Trim() }
    if ($null -eq $sig -and $l -match ':\s*(\d{1,3})\s*%\s*$') { $sig = [int]$Matches[1] }
  }
  if ($ssid) {
    $det += "SSID $ssid"
    if ($null -ne $sig) {
      $det += "sygnal $sig%"
      if ($sig -lt 40) { Add-Issue 'WARN' "slaby sygnal Wi-Fi ($sig%)" }
    }
    $okSum = "polaczono z $ssid"
  } else { $okSum = 'karta dziala, brak polaczenia Wi-Fi' }
  Complete-Check 'Wi-Fi' $okSum ($det -join '; ')
}

# ==================================================================== SIEC ===
function Get-PingStat($target, $count = 4) {
  $png = New-Object Net.NetworkInformation.Ping
  $ok = @()
  for ($k = 0; $k -lt $count; $k++) {
    try { $r = $png.Send($target, 1000); if ("$($r.Status)" -eq 'Success') { $ok += $r.RoundtripTime } } catch {}
  }
  $avg = if ($ok) { [math]::Round(($ok | Measure-Object -Average).Average) } else { $null }
  [pscustomobject]@{ Loss = [math]::Round(($count - $ok.Count) / $count * 100); Avg = $avg }
}

function Test-Network {
  Step 'Siec i Internet'
  foreach ($e in @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue |
        Where-Object { "$($_.Status)" -eq 'Up' -and "$($_.PhysicalMediaType)" -match '802\.3' })) {
    Start-Check
    if ($e.LinkSpeed -match '^(10|100) Mbps$') { Add-Issue 'WARN' "lacze $($e.LinkSpeed) - uszkodzony kabel albo stary router/switch" }
    Complete-Check 'Ethernet' "$($e.Name): $($e.LinkSpeed)" $e.InterfaceDescription
  }

  $cfg = @(Get-NetIPConfiguration -ErrorAction SilentlyContinue |
      Where-Object { $_.IPv4DefaultGateway -and "$($_.NetAdapter.Status)" -eq 'Up' })
  if (-not $cfg) { Add-Result 'CRIT' 'Siec' 'brak polaczenia z siecia (brak bramy domyslnej)' ''; return }
  Start-Check
  $c = $cfg[0]
  $gw = @($c.IPv4DefaultGateway)[0].NextHop
  $det = @(('{0}: {1}, router {2}' -f $c.InterfaceAlias, @($c.IPv4Address)[0].IPAddress, $gw))
  $p = Get-PingStat $gw
  if ($p.Loss -ge 100) { $det += 'router nie odpowiada na ping' }
  else {
    $det += "router $($p.Avg) ms"
    if ($p.Loss -gt 0) { Add-Issue 'WARN' "utrata pakietow do routera: $($p.Loss)%" }
  }
  $dnsOk = $true
  try {
    $sw = [Diagnostics.Stopwatch]::StartNew()
    [void][Net.Dns]::GetHostAddresses('www.microsoft.com')
    $det += "DNS $($sw.ElapsedMilliseconds) ms"
  } catch { $dnsOk = $false; Add-Issue 'CRIT' 'DNS nie dziala' }
  $httpsOk = $false
  if ($dnsOk) {
    try {
      $sw = [Diagnostics.Stopwatch]::StartNew()
      [void](Invoke-WebRequest -Uri 'https://www.microsoft.com/' -Method Head -UseBasicParsing -TimeoutSec 10 -ErrorAction Stop)
      $httpsOk = $true
      $det += "HTTPS $($sw.ElapsedMilliseconds) ms"
    } catch { Add-Issue 'CRIT' 'brak polaczenia HTTPS z Internetem' }
  }
  $pin = Get-PingStat '1.1.1.1'
  if ($pin.Loss -ge 100) { $pin = Get-PingStat '8.8.8.8' }
  if ($pin.Loss -lt 100) {
    $det += "Internet $($pin.Avg) ms"
    if ($pin.Loss -ge 25) { Add-Issue 'WARN' "utrata pakietow do Internetu: $($pin.Loss)%" }
    elseif ($pin.Avg -gt 150) { Add-Issue 'WARN' "duze opoznienie do Internetu: $($pin.Avg) ms" }
  } elseif ($httpsOk) { $det += 'ping do Internetu zablokowany' }
  Complete-Check 'Siec' 'router, DNS i Internet dzialaja' ($det -join '; ')
}

# ============================================================== URZADZENIA ===
function Test-Devices {
  Step 'Urzadzenia i sterowniki'
  Start-Check
  $det = @()
  $bad = @(Get-Cim Win32_PnPEntity -Filter 'ConfigManagerErrorCode <> 0')
  $dis = @($bad | Where-Object { $_.ConfigManagerErrorCode -eq 22 })
  $err = @($bad | Where-Object { $_.ConfigManagerErrorCode -ne 22 })
  if ($err) {
    Add-Issue 'WARN' "urzadzenia z bledem lub bez sterownika: $($err.Count)"
    $det += ($err | Select-Object -First 6 | ForEach-Object {
        $nm = if ($_.Name) { $_.Name } else { $_.DeviceID }
        '{0} (kod {1})' -f $nm, $_.ConfigManagerErrorCode }) -join ', '
  }
  if ($dis) { $det += "wylaczone recznie: $($dis.Count)" }
  $det += "kontrolery USB: $(@(Get-Cim Win32_USBController).Count)"
  Complete-Check 'Urzadzenia' 'wszystkie urzadzenia maja dzialajace sterowniki' ($det -join '; ')
}

# ======================================================== DZIENNIK ZDARZEN ===
function Get-Sample($events) {
  if ($events) { Short ("$($events[0].TimeCreated.ToString('yyyy-MM-dd HH:mm')): " + ("$($events[0].Message)" -split "`n")[0]) } else { '' }
}

function Test-EventLog {
  Step 'Dziennik zdarzen (14 dni)'
  $found = $false

  $whea = @(Get-Events @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WHEA-Logger'; StartTime = $Since })
  $wErr = @($whea | Where-Object { $_.Level -le 2 })
  $wWarn = @($whea | Where-Object { $_.Level -eq 3 })
  if ($wErr) { Add-Result 'CRIT' 'Bledy sprzetu' "WHEA: $($wErr.Count) nienaprawionych bledow sprzetowych (CPU/RAM/PCIe)" (Get-Sample $wErr); $found = $true }
  elseif ($wWarn) { Add-Result 'WARN' 'Bledy sprzetu' "WHEA: $($wWarn.Count) naprawionych bledow sprzetowych" (Get-Sample $wWarn); $found = $true }

  $bsod = @(Get-Events @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WER-SystemErrorReporting'; Id = 1001; StartTime = $Since })
  if ($bsod) {
    $lvl = if ($bsod.Count -ge 3) { 'CRIT' } else { 'WARN' }
    Add-Result $lvl 'Awarie BSOD' "bledy krytyczne systemu (niebieski ekran): $($bsod.Count)" (Get-Sample $bsod); $found = $true
  }

  $kp = @(Get-Events @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Kernel-Power'; Id = 41; StartTime = $Since })
  if ($kp) {
    Add-Result 'WARN' 'Wylaczenia' "nieoczekiwane wylaczenia/restarty: $($kp.Count)" 'zanik zasilania, przytrzymany przycisk, przegrzanie lub zawieszenie'
    $found = $true
  }

  $dk = @(Get-Events @{ LogName = 'System'; ProviderName = 'disk'; Id = 7, 11, 51, 153; StartTime = $Since })
  foreach ($pv in 'Ntfs', 'Microsoft-Windows-Ntfs', 'stornvme', 'storahci') {
    $dk += @(Get-Events @{ LogName = 'System'; ProviderName = $pv; Level = 1, 2; StartTime = $Since })
  }
  $dk = @($dk | Where-Object { $_ } | Sort-Object TimeCreated -Descending)
  if ($dk) { Add-Result 'WARN' 'Bledy dysku' "bledy dysku/systemu plikow w dzienniku: $($dk.Count)" (Get-Sample $dk); $found = $true }

  $th = @(Get-Events @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Kernel-Processor-Power'; Id = 37; StartTime = $Since })
  if ($th.Count -ge 20) {
    Add-Result 'INFO' 'Ograniczenia CPU' "firmware ograniczal predkosc procesora $($th.Count) razy" 'przegrzewanie albo slaby zasilacz/tryb oszczedzania'
    $found = $true
  }
  if (-not $found) { Add-Result 'OK' 'Dziennik' 'brak bledow sprzetowych, awarii i nieoczekiwanych wylaczen' '' }
}

# ============================================================== STABILNOSC ===
function Test-Stability {
  Step 'Stabilnosc'
  Start-Check
  $det = @()
  $crash = @(Get-Events @{ LogName = 'Application'; ProviderName = 'Application Error'; Id = 1000; StartTime = $Since } 2000)
  if ($crash) {
    $top = $crash | ForEach-Object { "$($_.Properties[0].Value)" } | Group-Object | Sort-Object Count -Descending |
      Select-Object -First 3 | ForEach-Object { '{0} x{1}' -f $_.Name, $_.Count }
    $det += "awarie programow: $($crash.Count) ($($top -join ', '))"
    if ($crash.Count -ge 20) { Add-Issue 'WARN' "czeste awarie programow (14 dni): $($crash.Count)" }
  }
  $rel = Get-Cim Win32_ReliabilityStabilityMetrics | Sort-Object TimeGenerated -Descending | Select-Object -First 1
  if ($rel) {
    $si = [math]::Round($rel.SystemStabilityIndex, 1)
    $det += "indeks niezawodnosci $si/10"
    if ($si -lt 3) { Add-Issue 'WARN' "niski indeks niezawodnosci: $si/10" }
  }
  if ($IsAdm) {
    try {
      $st = "$((Repair-WindowsImage -Online -CheckHealth -ErrorAction Stop).ImageHealthState)"
      if ($st -eq 'Healthy') { $det += 'obraz systemu OK' }
      else { Add-Issue 'WARN' "obraz systemu: $st (napraw: DISM /Online /Cleanup-Image /RestoreHealth)" }
    } catch { $det += 'nie udalo sie sprawdzic obrazu systemu' }
    $md = @(Get-ChildItem "$env:SystemRoot\Minidump" -Filter *.dmp -ErrorAction SilentlyContinue |
        Where-Object { $_.LastWriteTime -gt $Since })
    if ($md) { $det += "zrzuty awarii (minidump): $($md.Count)" }
  } else { $det += 'obraz systemu: wymagany administrator' }
  Complete-Check 'Stabilnosc' 'system stabilny' ($det -join '; ')
}

# ================================================================== RAPORT ===
function Get-Badge($l) {
  switch ($l) {
    'OK' { '[  OK  ]', 'Green' }
    'WARN' { '[UWAGA ]', 'Yellow' }
    'CRIT' { '[ KRYT ]', 'Red' }
    'INFO' { '[ INFO ]', 'Cyan' }
    default { '[POMIN.]', 'DarkGray' }
  }
}

function Write-Table([switch]$ToFile) {
  $sb = New-Object Text.StringBuilder
  $w = {
    param($t, $c, $nl = $true)
    if ($ToFile) { [void]$sb.Append($t); if ($nl) { [void]$sb.AppendLine() } }
    elseif ($nl) { Out-Line $t $c } else { Out-Line $t $c -NoNewline }
  }
  $opt = ''
  if ($CanAsk) { $opt += ', interaktywny' }
  if ($IsAdm) { $opt += ', administrator' }
  $line = '-' * 90
  & $w ''
  & $w ('DIAGNOSTYKA WINDOWS  (v{0}, tryb: {1}{2}, {3})' -f $VERSION, $TestMode, $opt, (Get-Date -Format 'yyyy-MM-dd HH:mm')) 'White'
  & $w $line
  foreach ($r in $Results) {
    $b, $c = Get-Badge $r.Status
    & $w ('{0,-15}' -f $r.Component) '' $false
    & $w $b $c $false
    & $w (' ' + $r.Summary) ''
    if ($r.Detail) { & $w ((' ' * 16) + $r.Detail) 'DarkGray' }
  }
  & $w $line
  $cnt = @{}
  foreach ($s in 'OK', 'WARN', 'CRIT', 'INFO', 'SKIP') { $cnt[$s] = @($Results | Where-Object { $_.Status -eq $s }).Count }
  & $w ('Podsumowanie: {0} OK, {1} uwag, {2} krytycznych, {3} info, {4} pominietych' -f $cnt['OK'], $cnt['WARN'], $cnt['CRIT'], $cnt['INFO'], $cnt['SKIP'])
  switch ($script:ExitCode) {
    0 { & $w 'WYNIK: system i sprzet sprawne' 'Green' }
    1 { & $w 'WYNIK: dziala, sa uwagi do sprawdzenia' 'Yellow' }
    default { & $w 'WYNIK: wykryto powazne problemy' 'Red' }
  }
  & $w 'Pelny test RAM: mdsched.exe. Pliki systemowe: sfc /scannow (jako administrator).' 'DarkGray'
  if ($ToFile) { $sb.ToString() }
}

function Write-Json {
  [pscustomobject][ordered]@{
    version   = $VERSION
    mode      = $TestMode
    model     = $script:Model
    os        = $script:OsName
    cpu       = $script:CpuModel
    exit_code = $script:ExitCode
    checks    = @($Results | ForEach-Object {
        [pscustomobject][ordered]@{ component = $_.Component; status = $_.Status; summary = $_.Summary; detail = $_.Detail } })
  } | ConvertTo-Json -Depth 4
}

# ==================================================================== MAIN ===
# Uprawnienia administratora: nowe okno PowerShell z UAC i tymi samymi opcjami
if (-not $IsAdm -and ($Admin -or $CanAsk)) {
  $want = [bool]$Admin
  if (-not $want) {
    Note 'SMART dyskow, temperatury i sprawdzenie obrazu systemu wymagaja uprawnien administratora.'
    $want = (Ask 'Uruchomic diagnostyke jako administrator (okno UAC)?') -eq 0
  }
  if ($want -and $PSCommandPath) {
    $al = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-NoExit', '-File', ('"{0}"' -f $PSCommandPath))
    foreach ($sn in 'Quick', 'Full', 'Interactive', 'Json', 'NoColor', 'NoReport') {
      if ((Get-Variable -Name $sn -ValueOnly).IsPresent) { $al += "-$sn" }
    }
    try {
      Start-Process -FilePath powershell.exe -Verb RunAs -ArgumentList $al -ErrorAction Stop
      Out-Line 'Diagnostyka dziala dalej w nowym oknie (administrator).' 'Green'
      exit 0
    } catch { Out-Line '   Brak zgody na uprawnienia administratora - kontynuacja bez nich.' 'Yellow' }
  }
}

$script:Tmp = Join-Path $env:TEMP ('win_hwtest.{0}' -f $PID)
New-Item -ItemType Directory -Path $script:Tmp -Force | Out-Null
$started = Get-Date
try {
  Set-Awake $true
  Get-SystemInfo
  $tests = 'Test-System', 'Test-Security', 'Test-Battery', 'Test-Storage', 'Test-Cpu', 'Test-Ram', 'Test-DiskIo',
  'Test-Gpu', 'Test-Audio', 'Test-Camera', 'Test-Input', 'Test-Bluetooth', 'Test-Wifi', 'Test-Network',
  'Test-Devices', 'Test-EventLog', 'Test-Stability'
  foreach ($t in $tests) {
    try { & $t } catch {
      Write-Host ''
      Add-Result 'WARN' ($t -replace '^Test-', '') "blad testu: $(Short $_.Exception.Message)" ''
    }
  }
} finally {
  Set-Awake $false
  Remove-Item -LiteralPath $script:Tmp -Recurse -Force -ErrorAction SilentlyContinue
  if ($script:IoFile) { Remove-Item -LiteralPath $script:IoFile -Force -ErrorAction SilentlyContinue }
}

Step ('Gotowe w {0:N0} s.' -f ((Get-Date) - $started).TotalSeconds)
if ($Json) { Write-Json } else { Write-Table }
if (-not $NoReport) {
  $rf = Join-Path $HOME ('win_hwtest_{0}.txt' -f (Get-Date -Format 'yyyyMMdd_HHmmss'))
  try {
    Write-Table -ToFile | Set-Content -LiteralPath $rf -Encoding UTF8 -ErrorAction Stop
    Out-Line "Raport zapisano: $rf" 'DarkGray'
  } catch {}
}
exit $script:ExitCode
