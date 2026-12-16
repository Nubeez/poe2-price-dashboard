# POE2 시세 대시보드 - 켜져 있는 프로그램 끄기 (설치·업데이트·제거할 때 사용)
# -Purge: 내 계정 전용 폴더(저장된 로그인 값, 기록)까지 지움
param([switch]$Purge)
$ErrorActionPreference = 'SilentlyContinue'
$me = Split-Path -Parent $MyInvocation.MyCommand.Path
$server = Join-Path $me 'server.ps1'
$dataDir = Join-Path $env:LOCALAPPDATA 'POE2시세대시보드'
$profile = Join-Path $dataDir 'login_profile'
function Has([string]$text, [string]$part) { return ($text -and $text.IndexOf($part, [StringComparison]::OrdinalIgnoreCase) -ge 0) }
# 이 폴더의 server.ps1 을 돌리는 PowerShell 만 끔 (다른 PowerShell 은 건드리지 않음)
Get-CimInstance Win32_Process -Filter "Name='powershell.exe' OR Name='pwsh.exe'" | Where-Object { Has $_.CommandLine $server } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
# 이 프로그램 전용 로그인 창(전용 프로필 폴더를 쓰는 크롬·엣지)만 닫음. 평소 쓰는 브라우저는 건드리지 않음
Get-CimInstance Win32_Process -Filter "Name='chrome.exe' OR Name='msedge.exe'" | Where-Object { Has $_.CommandLine $profile } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
Start-Sleep -Milliseconds 600
Remove-Item -LiteralPath (Join-Path $dataDir 'running.json') -Force
if ($Purge -and (Split-Path $dataDir -Leaf) -eq 'POE2시세대시보드') {
  for ($i = 0; $i -lt 5 -and (Test-Path -LiteralPath $dataDir); $i++) { Remove-Item -LiteralPath $dataDir -Recurse -Force; if (Test-Path -LiteralPath $dataDir) { Start-Sleep -Milliseconds 500 } }
}
