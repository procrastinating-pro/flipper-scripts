# =============================================================================
#  win_audio.ps1 - reset dzwieku Windows:
#    urzadzenia audio i ich stan, glosnosc i wyciszenie domyslnego wyjscia
#    (wlaczenie po potwierdzeniu), restart uslug dzwieku (Audiosrv,
#    AudioEndpointBuilder); wylaczenie i wlaczenie urzadzenia z bledem
#    i dzwiek testowy tylko po potwierdzeniu.
#  Wymaga uprawnien administratora - sam prosi o nie oknem UAC.
#  Po zakonczeniu usuwa swoj plik.
#  Tylko znaki ASCII: Windows PowerShell 5.1 czyta pliki bez BOM jako ANSI.
# =============================================================================
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'

$isAdm = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
  [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdm) {
  Write-Host 'Reset dzwieku wymaga uprawnien administratora - potwierdz w oknie UAC.' -ForegroundColor Yellow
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

try { $Host.UI.RawUI.WindowTitle = 'Reset dzwieku' } catch {}
Write-Host '== Reset dzwieku ==' -ForegroundColor White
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

# Glosnosc i wyciszenie domyslnego wyjscia (Core Audio, IAudioEndpointVolume)
$audioOk = $false
try {
  Add-Type -ErrorAction Stop -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
[Guid("5CDF2C82-841E-4546-9722-0CF74078229A"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IAudioEndpointVolume {
  int f(); int g(); int h(); int i();
  int SetMasterVolumeLevelScalar(float fLevel, Guid pguidEventContext);
  int j();
  int GetMasterVolumeLevelScalar(out float pfLevel);
  int k(); int l(); int m(); int n();
  int SetMute([MarshalAs(UnmanagedType.Bool)] bool bMute, Guid pguidEventContext);
  int GetMute(out bool pbMute);
}
[Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMMDevice { int Activate(ref Guid id, int clsCtx, int activationParams, out IAudioEndpointVolume aev); }
[Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IMMDeviceEnumerator { int f(); int GetDefaultAudioEndpoint(int dataFlow, int role, out IMMDevice endpoint); }
[ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")] class MMDeviceEnumeratorComObject { }
public static class WinAudio {
  static IAudioEndpointVolume Vol() {
    var en = new MMDeviceEnumeratorComObject() as IMMDeviceEnumerator;
    IMMDevice dev = null;
    Marshal.ThrowExceptionForHR(en.GetDefaultAudioEndpoint(0, 1, out dev));
    IAudioEndpointVolume epv = null;
    var id = typeof(IAudioEndpointVolume).GUID;
    Marshal.ThrowExceptionForHR(dev.Activate(ref id, 23, 0, out epv));
    return epv;
  }
  public static float Volume {
    get { float v = -1; Marshal.ThrowExceptionForHR(Vol().GetMasterVolumeLevelScalar(out v)); return v; }
    set { Marshal.ThrowExceptionForHR(Vol().SetMasterVolumeLevelScalar(value, Guid.Empty)); }
  }
  public static bool Mute {
    get { bool m; Marshal.ThrowExceptionForHR(Vol().GetMute(out m)); return m; }
    set { Marshal.ThrowExceptionForHR(Vol().SetMute(value, Guid.Empty)); }
  }
}
'@
  $audioOk = $true
} catch {}

function Show-Stan {
  $dev = @(Get-PnpDevice -Class AudioEndpoint -PresentOnly -ErrorAction SilentlyContinue | Sort-Object FriendlyName)
  if (-not $dev.Count) { Write-Host '   brak urzadzen audio (glosnikow, sluchawek, mikrofonow)' -ForegroundColor Yellow }
  foreach ($d in $dev) {
    $k = if ($d.Status -eq 'OK') { 'Gray' } else { 'Yellow' }
    Write-Host ('   [{0,-7}] {1}' -f $d.Status, $d.FriendlyName) -ForegroundColor $k
  }
  if ($audioOk) {
    try { Write-Host ('   domyslne wyjscie: glosnosc {0:N0}%, wyciszone: {1}' -f ([WinAudio]::Volume * 100), $(if ([WinAudio]::Mute) { 'TAK' } else { 'nie' })) }
    catch { Write-Host '   brak domyslnego wyjscia dzwieku' -ForegroundColor Yellow }
  }
}

Krok 'Karty dzwiekowe' {
  $k = @(Get-PnpDevice -Class MEDIA -PresentOnly -ErrorAction SilentlyContinue)
  if (-not $k.Count) { Write-Host '   nie znaleziono karty dzwiekowej - sprawdz sterownik w Menedzerze urzadzen' -ForegroundColor Yellow }
  foreach ($d in $k) {
    $c = if ($d.Status -eq 'OK') { 'Gray' } else { 'Yellow' }
    Write-Host ('   [{0,-7}] {1}' -f $d.Status, $d.FriendlyName) -ForegroundColor $c
  }
}
Krok 'Urzadzenia audio i glosnosc' { Show-Stan }

if ($audioOk) {
  try {
    if ([WinAudio]::Mute -and (Pytaj '   Dzwiek jest WYCISZONY. Wlaczyc? [t/N]')) { [WinAudio]::Mute = $false; Write-Host '   wlaczony' }
    if ([WinAudio]::Volume -lt 0.1 -and (Pytaj '   Glosnosc jest bardzo niska. Ustawic 50%? [t/N]')) { [WinAudio]::Volume = 0.5; Write-Host '   ustawiono 50%' }
  } catch {}
}

Krok 'Restart uslug dzwieku (dzwiek zniknie na kilka sekund)' {
  foreach ($n in 'AudioEndpointBuilder', 'Audiosrv') {
    $s = Get-Service -Name $n -ErrorAction Stop
    if ($s.StartType -eq 'Disabled') {
      Write-Host "   ! usluga $n byla wylaczona - wlaczam (Automatyczny)" -ForegroundColor Yellow
      Set-Service -Name $n -StartupType Automatic
    }
  }
  # Restart AudioEndpointBuilder zatrzymuje tez zalezna od niej usluge Audiosrv
  Restart-Service -Name AudioEndpointBuilder -Force -ErrorAction Stop
  Start-Service -Name Audiosrv -ErrorAction Stop
  Start-Sleep -Seconds 2
  Write-Host '   Audiosrv i AudioEndpointBuilder zrestartowane'
}

$zle = @(Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object {
    $_.Class -in 'MEDIA', 'AudioEndpoint' -and $_.Status -notin 'OK', 'Unknown' })
if ($zle.Count) {
  Write-Host ''
  Write-Host "Urzadzenia z bledem: $(($zle | ForEach-Object { $_.FriendlyName }) -join ', ')" -ForegroundColor Yellow
  if (Pytaj 'Wylaczyc je i wlaczyc ponownie (jak odlaczenie i podlaczenie)? [t/N]') {
    Krok 'Ponowne wlaczenie urzadzen' {
      foreach ($d in $zle) {
        Disable-PnpDevice -InstanceId $d.InstanceId -Confirm:$false -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 2
        Enable-PnpDevice -InstanceId $d.InstanceId -Confirm:$false -ErrorAction Stop
        Write-Host "   $($d.FriendlyName): wlaczone ponownie"
      }
    }
  }
}

Krok 'Stan po resecie' { Show-Stan }

Write-Host ''
if (Pytaj 'Odtworzyc dzwiek testowy? [t/N]') {
  try {
    $wav = Join-Path $env:SystemRoot 'Media\Windows Notify System Generic.wav'
    if (-not (Test-Path -LiteralPath $wav)) { $wav = Join-Path $env:SystemRoot 'Media\chimes.wav' }
    (New-Object System.Media.SoundPlayer $wav).PlaySync()
  } catch { [System.Media.SystemSounds]::Asterisk.Play() }
}

Write-Host ''
if ($script:bledy -eq 0) { Write-Host '== Gotowe: dzwiek zresetowany ==' -ForegroundColor Green }
else { Write-Host "== Zakonczono z bledami: $($script:bledy) ==" -ForegroundColor Red }
Write-Host 'Wybor wyjscia: Ustawienia > System > Dzwiek. Sluchawki Bluetooth: reset-bluetooth-windows.txt.' -ForegroundColor DarkGray

Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue
