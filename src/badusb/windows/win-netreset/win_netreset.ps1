# =============================================================================
#  win_netreset.ps1 - naprawa polaczenia sieciowego Windows:
#    test (karta, brama, DNS, internet) -> lekki reset (cache DNS i ARP,
#    odnowienie DHCP, restart kart sieciowych) -> test; pelny reset stosu
#    sieciowego (winsock, TCP/IP, wymaga restartu) tylko po potwierdzeniu.
#  Wymaga uprawnien administratora - sam prosi o nie oknem UAC.
#  Po zakonczeniu usuwa swoj plik; jesli trzeba, proponuje restart.
#  Tylko znaki ASCII: Windows PowerShell 5.1 czyta pliki bez BOM jako ANSI.
# =============================================================================
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'

$isAdm = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
  [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdm) {
  Write-Host 'Reset sieci wymaga uprawnien administratora - potwierdz w oknie UAC.' -ForegroundColor Yellow
  try {
    Start-Process -FilePath powershell.exe -Verb RunAs -ErrorAction Stop -ArgumentList @(
      '-NoProfile', '-ExecutionPolicy', 'Bypass', '-NoExit', '-File', ('"{0}"' -f $PSCommandPath))
    Write-Host 'Reset sieci dziala w nowym oknie (administrator). To okno mozna zamknac.' -ForegroundColor Green
  } catch {
    Write-Host 'BLAD: brak zgody na uprawnienia administratora - reset przerwany.' -ForegroundColor Red
    Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue
  }
  return
}

try { $Host.UI.RawUI.WindowTitle = 'Reset sieci Windows' } catch {}
$osn = (Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue).Caption
Write-Host "== Reset sieci: $osn ==" -ForegroundColor White

$script:bledy = 0
$script:restart = $false
$testHost = 'www.msftconnecttest.com'
$testUrl = 'http://www.msftconnecttest.com/connecttest.txt'   # test lacznosci uzywany przez Windows (NCSI)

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
function Test-Ping([string]$Adres) {
  if (-not $Adres) { return $false }
  $p = New-Object System.Net.NetworkInformation.Ping
  try {
    foreach ($i in 1..2) { if ($p.Send($Adres, 1000).Status -eq 'Success') { return $true } }
  } catch {} finally { $p.Dispose() }
  $false
}
function Linia([bool]$Ok, [string]$Co, [string]$Opis, [bool]$Waz = $true) {
  if ($Ok) { Write-Host "   [OK] $Co" -NoNewline -ForegroundColor Green }
  elseif ($Waz) { Write-Host "   [--] $Co" -NoNewline -ForegroundColor Red }
  else { Write-Host "   [ ?] $Co" -NoNewline -ForegroundColor Yellow }
  if ($Opis) { Write-Host ": $Opis" } else { Write-Host '' }
}
# Test lacznosci; zwraca $true, gdy dziala DNS i internet (HTTP)
function Test-Siec {
  $cfg = @(Get-NetIPConfiguration -ErrorAction SilentlyContinue |
      Where-Object { $_.NetAdapter.Status -eq 'Up' -and $_.IPv4DefaultGateway })
  $karty = ($cfg | ForEach-Object { $_.InterfaceAlias }) -join ', '
  Linia ([bool]$cfg.Count) 'Polaczenie z siecia' $(if ($cfg.Count) { $karty } else { 'brak karty z brama domyslna' })
  $gw = if ($cfg.Count) { "$($cfg[0].IPv4DefaultGateway[0].NextHop)" } else { '' }
  if ($gw) {
    $ip = "$(@($cfg[0].IPv4Address)[0].IPAddress)"
    if ($ip -like '169.254.*') { Linia $false 'Adres IP' "$ip (APIPA - brak odpowiedzi serwera DHCP)" }
    Linia (Test-Ping $gw) 'Brama (router)' $gw $false
    $dns = @($cfg[0].DNSServer | Where-Object { $_.AddressFamily -eq 2 } | ForEach-Object { $_.ServerAddresses }) -join ', '
    if ($dns) { Write-Host "        serwery DNS: $dns" -ForegroundColor DarkGray }
  }
  Linia ((Test-Ping '1.1.1.1') -or (Test-Ping '8.8.8.8')) 'Ping do internetu (1.1.1.1 / 8.8.8.8)' '' $false
  $dnsOk = $false
  try {
    $a = @(Resolve-DnsName -Name $testHost -Type A -DnsOnly -QuickTimeout -ErrorAction Stop | Where-Object { $_.IPAddress })
    $dnsOk = [bool]$a.Count
  } catch {}
  Linia $dnsOk 'DNS' $testHost
  $httpOk = $false; $opis = ''
  try {
    $r = Invoke-WebRequest -Uri $testUrl -UseBasicParsing -TimeoutSec 10 -ErrorAction Stop
    $httpOk = "$($r.Content)".Trim() -eq 'Microsoft Connect Test'
    if (-not $httpOk) { $opis = 'inna odpowiedz - siec moze wymagac logowania w przegladarce (hotel, lotnisko)' }
  } catch { $opis = $_.Exception.Message }
  Linia $httpOk 'Internet (HTTP)' $opis
  $dnsOk -and $httpOk
}
function Wait-Siec([int]$Sek) {
  $lim = (Get-Date).AddSeconds($Sek)
  while ((Get-Date) -lt $lim) {
    if (Get-NetIPConfiguration -ErrorAction SilentlyContinue |
        Where-Object { $_.NetAdapter.Status -eq 'Up' -and $_.IPv4DefaultGateway }) { Start-Sleep -Seconds 3; return }
    Start-Sleep -Seconds 2
  }
}

# ------------------------------------------------------------ TEST ---
$ok = $false
Krok 'Test polaczenia' {
  $script:ok = Test-Siec
  $px = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction SilentlyContinue
  if ($px.ProxyEnable -eq 1) { Write-Host "   INFO: wlaczony serwer proxy: $($px.ProxyServer) (Ustawienia > Siec > Serwer proxy)" -ForegroundColor Yellow }
  $hosts = Join-Path $env:SystemRoot 'System32\drivers\etc\hosts'
  $wpisy = @(Get-Content -LiteralPath $hosts -ErrorAction SilentlyContinue | Where-Object { $_ -match '^\s*[^#\s]' })
  if ($wpisy.Count) { Write-Host "   INFO: plik hosts zawiera wpisy: $($wpisy.Count) ($hosts)" -ForegroundColor Yellow }
}

$off = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Disabled' })
if ($off.Count) {
  Write-Host ''
  Write-Host "Wylaczone karty sieciowe: $(($off | ForEach-Object { $_.Name }) -join ', ')" -ForegroundColor Yellow
  if (Pytaj 'Wlaczyc je? [t/N]') {
    Krok 'Wlaczanie kart sieciowych' { $off | Enable-NetAdapter -Confirm:$false -ErrorAction Stop; Wait-Siec 20; Write-Host '   wlaczone' }
  }
}

$lekki = $true
if ($ok) {
  Write-Host ''
  Write-Host 'Siec dziala.' -ForegroundColor Green
  $lekki = Pytaj 'Mimo to wykonac lekki reset (cache DNS, DHCP, restart kart)? [t/N]'
}

# ---------------------------------------------------- LEKKI RESET ---
if ($lekki) {
  Krok 'Czyszczenie cache DNS i ARP' {
    Clear-DnsClientCache -ErrorAction Stop
    & netsh.exe interface ip delete arpcache | Out-Null
    Write-Host '   wyczyszczono'
  }
  Krok 'Odnowienie adresow DHCP (ipconfig /release, /renew)' {
    $dhcp = @(Get-NetIPInterface -AddressFamily IPv4 -Dhcp Enabled -ConnectionState Connected -ErrorAction SilentlyContinue |
        Where-Object { $_.InterfaceAlias -notlike 'Loopback*' } | ForEach-Object { $_.InterfaceAlias })
    if (-not $dhcp.Count) { Write-Host '   brak polaczonych kart z DHCP - pomijam'; return }
    foreach ($a in $dhcp) {
      Write-Host "   $a"
      & ipconfig.exe /release "$a" | Out-Null
      & ipconfig.exe /renew "$a" | Out-Null
    }
  }
  Krok 'Restart kart sieciowych' {
    $up = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -ne 'Disabled' })
    if (-not $up.Count) { Write-Host '   brak kart sieciowych'; return }
    foreach ($n in $up) {
      Write-Host "   $($n.Name) ($($n.InterfaceDescription))"
      try { Restart-NetAdapter -Name $n.Name -Confirm:$false -ErrorAction Stop }
      catch { Write-Host "   nie udalo sie: $($_.Exception.Message)" -ForegroundColor Yellow }
    }
    Write-Host '   czekam na polaczenie (do 40 s)...'
    Wait-Siec 40
  }
  Krok 'Test po lekkim resecie' { $script:ok = Test-Siec }
}

# ---------------------------------------------------- PELNY RESET ---
if (-not $ok) {
  Write-Host ''
  Write-Host 'Pelny reset stosu sieciowego: netsh winsock reset, netsh int ip reset (IPv4 i IPv6).' -ForegroundColor Yellow
  Write-Host '  - wymaga restartu komputera' -ForegroundColor Yellow
  Write-Host '  - kasuje recznie ustawione adresy IP i DNS (zostana zapisane do pliku na pulpicie)' -ForegroundColor Yellow
  Write-Host '  - niektore VPN, antywirusy i zapory trzeba potem zainstalowac ponownie' -ForegroundColor Yellow
  $stat = @(Get-NetIPInterface -AddressFamily IPv4 -Dhcp Disabled -ConnectionState Connected -ErrorAction SilentlyContinue |
      Where-Object { $_.InterfaceAlias -notlike 'Loopback*' })
  foreach ($s in $stat) { Write-Host "  ! karta $($s.InterfaceAlias) ma statyczny adres IP" -ForegroundColor Yellow }
  if (Pytaj 'Wykonac pelny reset? [t/N]') {
    Krok 'Zapis biezacej konfiguracji sieci' {
      $plik = Join-Path ([Environment]::GetFolderPath('Desktop')) ('siec-przed-resetem-{0:yyyyMMdd-HHmm}.txt' -f (Get-Date))
      $txt = @(& ipconfig.exe /all) + '' + (Get-NetIPConfiguration -Detailed -ErrorAction SilentlyContinue | Out-String) +
        '' + @(& netsh.exe winhttp show proxy)
      $txt | Set-Content -LiteralPath $plik -Encoding UTF8 -ErrorAction Stop
      Write-Host "   $plik"
    }
    Krok 'Reset Winsock' {
      & netsh.exe winsock reset | Out-Null
      if ($LASTEXITCODE -ne 0) { throw "netsh zakonczyl sie kodem $LASTEXITCODE" }
      Write-Host '   zresetowano'; $script:restart = $true
    }
    Krok 'Reset TCP/IP' {
      foreach ($v in 'ip', 'ipv6') {
        & netsh.exe int $v reset | Out-Null
        if ($LASTEXITCODE -ne 0) { Write-Host "   netsh int $v reset: kod $LASTEXITCODE (czesc ustawien mogla zostac)" -ForegroundColor Yellow }
      }
      Write-Host '   zresetowano'; $script:restart = $true
    }
  } else {
    Write-Host '   Pelny reset pominiety.'
  }
}

# --------------------------------------------------------- RAPORT ---
Write-Host ''
if ($script:restart) { Write-Host 'UWAGA: wymagany restart systemu, zeby reset zadzialal' -ForegroundColor Yellow }
if ($ok) { Write-Host '== Gotowe: siec dziala ==' -ForegroundColor Green }
elseif ($script:restart) { Write-Host '== Reset wykonany - po restarcie sprawdz polaczenie ==' -ForegroundColor Yellow }
else {
  Write-Host '== Siec nadal nie dziala ==' -ForegroundColor Red
  Write-Host 'Sprawdz kabel / router (wylacz na 30 s), haslo Wi-Fi albo uzyj: Ustawienia > Siec i Internet >' -ForegroundColor DarkGray
  Write-Host 'Zaawansowane ustawienia sieci > Resetowanie sieci (instaluje karty od nowa).' -ForegroundColor DarkGray
}
if ($script:bledy) { Write-Host "Bledy: $($script:bledy)" -ForegroundColor Red }

Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue

if ($script:restart -and (Pytaj 'Uruchomic ponownie teraz? [t/N]')) {
  & shutdown.exe /r /t 30 /c 'Restart po resecie sieci (anuluj: shutdown /a)'
  Write-Host 'Restart za 30 s. Zapisz otwarte pliki. Anulowanie: shutdown /a'
}
