# =============================================================================
#  win_explorer.ps1 - restart Eksploratora Windows i odbudowa bufora ikon:
#    zamyka explorer.exe, usuwa bufor ikon i miniatur (iconcache, thumbcache),
#    odswieza skojarzenia ikon (ie4uinit), uruchamia Eksplorator ponownie,
#    restartuje menu Start i wyszukiwanie.
#  Pomaga na zawieszony pasek zadan, menu Start i zle albo puste ikony.
#  Nie wymaga uprawnien administratora. Po zakonczeniu usuwa swoj plik.
#  Tylko znaki ASCII: Windows PowerShell 5.1 czyta pliki bez BOM jako ANSI.
# =============================================================================
$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'

try { $Host.UI.RawUI.WindowTitle = 'Restart Eksploratora' } catch {}
Write-Host '== Restart Eksploratora i bufora ikon ==' -ForegroundColor White
Write-Host 'Otwarte okna Eksploratora plikow zostana zamkniete; pasek zadan zniknie na kilka sekund.' -ForegroundColor Yellow
Start-Sleep -Seconds 3

$script:bledy = 0
$cacheDir = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Explorer'

function Krok([string]$Nazwa, [scriptblock]$Blok) {
  Write-Host ''
  Write-Host "-> $Nazwa" -ForegroundColor Cyan
  try { & $Blok } catch {
    Write-Host "BLAD: $Nazwa - $($_.Exception.Message)" -ForegroundColor Red
    $script:bledy++
  }
}
function Stop-Explorer {
  Get-Process -Name explorer -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  Start-Sleep -Milliseconds 800
}
function Get-CacheFiles {
  $f = @(Get-ChildItem -LiteralPath $cacheDir -File -Force -ErrorAction SilentlyContinue |
      Where-Object { $_.Name -like 'iconcache*.db' -or $_.Name -like 'thumbcache*.db' })
  $old = Join-Path $env:LOCALAPPDATA 'IconCache.db'
  if (Test-Path -LiteralPath $old) { $f += Get-Item -LiteralPath $old -Force }
  $f
}

$pliki = @(Get-CacheFiles)
$rozmiar = ($pliki | Measure-Object Length -Sum).Sum

Krok 'Zamykanie Eksploratora' {
  # Windows potrafi sam uruchomic Eksplorator ponownie - dlatego usuwanie bufora ma kilka prob
  Stop-Explorer
  Write-Host '   zamkniety'
}

Krok 'Bufor ikon i miniatur' {
  $usun = 0; $zost = 0
  # Kilka prob: Eksplorator potrafi wstac sam i znow zablokowac pliki
  foreach ($i in 1..4) {
    $zost = 0
    foreach ($f in @(Get-CacheFiles)) {
      try { Remove-Item -LiteralPath $f.FullName -Force -ErrorAction Stop; $usun++ } catch { $zost++ }
    }
    if (-not $zost) { break }
    Stop-Explorer
  }
  Write-Host ('   usunieto plikow: {0} ({1:N0} MB)' -f $usun, ($rozmiar / 1MB))
  if ($zost) { Write-Host "   zablokowanych: $zost - zostana odbudowane po restarcie komputera" -ForegroundColor Yellow }
}

Krok 'Odswiezenie skojarzen ikon (ie4uinit)' {
  $ie = Join-Path $env:SystemRoot 'System32\ie4uinit.exe'
  if (-not (Test-Path -LiteralPath $ie)) { Write-Host '   niedostepne - pomijam'; return }
  & $ie -show
  Write-Host '   gotowe'
}

Krok 'Uruchamianie Eksploratora' {
  Start-Sleep -Seconds 1
  if (-not (Get-Process -Name explorer -ErrorAction SilentlyContinue)) { Start-Process explorer.exe }
  $lim = (Get-Date).AddSeconds(15)
  while (-not (Get-Process -Name explorer -ErrorAction SilentlyContinue) -and (Get-Date) -lt $lim) { Start-Sleep -Milliseconds 500 }
  if (-not (Get-Process -Name explorer -ErrorAction SilentlyContinue)) { throw 'Eksplorator nie wstal - uruchom go: Ctrl+Shift+Esc > Uruchom nowe zadanie > explorer' }
  Write-Host '   dziala'
}

Krok 'Menu Start, wyszukiwanie, centrum powiadomien' {
  $n = @(Get-Process -Name StartMenuExperienceHost, SearchHost, SearchApp, ShellExperienceHost -ErrorAction SilentlyContinue)
  if (-not $n.Count) { Write-Host '   nic nie dziala - pomijam'; return }
  # Windows uruchamia je sam przy nastepnym uzyciu
  $n | Stop-Process -Force -ErrorAction SilentlyContinue
  Write-Host "   zrestartowano: $(($n | ForEach-Object { $_.Name } | Sort-Object -Unique) -join ', ')"
}

Write-Host ''
if ($script:bledy -eq 0) { Write-Host '== Gotowe: Eksplorator zrestartowany, bufor ikon odbudowany ==' -ForegroundColor Green }
else { Write-Host "== Zakonczono z bledami: $($script:bledy) ==" -ForegroundColor Red }
Write-Host 'Ikony i miniatury moga przez chwile ladowac sie wolniej - Windows buduje bufor od nowa.' -ForegroundColor DarkGray

Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue
