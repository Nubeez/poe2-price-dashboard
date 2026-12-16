# POE2 대시보드 v0.6 윈도우 시험 2: Path of Building 코드 방식. 설치본은 건드리지 않음(임시 폴더에서 따로 켬)
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$tmp = Join-Path $env:TEMP 'poe2test'
if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
New-Item -ItemType Directory -Force -Path "$tmp\app", "$tmp\lad" | Out-Null
Copy-Item "$here\server.ps1", "$here\poe2-price.html", "$here\stop.ps1", "$here\app.ico" "$tmp\app\"
$out = @()
function Say($s) { $script:out += $s; Write-Host $s; $script:out | Set-Content (Join-Path $here 'wintest2_result.txt') -Encoding UTF8 }
$regPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\POE2시세대시보드'
$regOld = $null; try { $regOld = (Get-ItemProperty -Path $regPath -Name DisplayVersion -ErrorAction Stop).DisplayVersion } catch {}
$clipOld = $null; try { $clipOld = Get-Clipboard -Raw } catch {}
$code = ([IO.File]::ReadAllText("$here\pob_code.txt")).Trim()
Say ("PowerShell " + $PSVersionTable.PSVersion)
# 1) 클립보드 판별 함수만 떼어 시험
$ast = [System.Management.Automation.Language.Parser]::ParseFile("$tmp\app\server.ps1", [ref]$null, [ref]$null)
$ast.FindAll({ $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true) | Where-Object { $_.Name -eq 'Clip-Kind' } | ForEach-Object { . ([scriptblock]::Create($_.Extent.Text)) }
Say ("[판별] PoB 코드 → " + (Clip-Kind $code) + " / 짧은 글 → " + (Clip-Kind 'hello world 1234') + " / 깨진 코드(eN+기호) → " + (Clip-Kind ('eN' + ('A' * 250) + '!')))
function Call([int]$p, [string]$tok, [string]$path) {
  $req = [Net.HttpWebRequest]::Create("http://localhost:$p$path"); $req.Proxy = $null; $req.Timeout = 60000; $req.Headers.Add('X-Poe2-Token', $tok)
  try { $r = $req.GetResponse() } catch [Net.WebException] { $r = $_.Exception.Response; if (-not $r) { return "ERR " + $_.Exception.Message } }
  $sr = New-Object IO.StreamReader($r.GetResponseStream(), [Text.Encoding]::UTF8); $b = $sr.ReadToEnd(); $sr.Close()
  return ([int]$r.StatusCode).ToString() + ' ' + $b
}
# 2) 새 실행기를 임시 폴더에서 켬
$env:LOCALAPPDATA = "$tmp\lad"
$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$proc = Start-Process -FilePath $ps -WindowStyle Hidden -PassThru -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "$tmp\app\server.ps1", '-Hidden', '-ReloadFrom', '8788')
$port = 0
for ($i = 0; $i -lt 30 -and -not $port; $i++) { Start-Sleep 1; try { $port = [int](([IO.File]::ReadAllText("$tmp\lad\POE2시세대시보드\running.json") | ConvertFrom-Json).port) } catch {} }
if (-not $port) { Say '[새 버전] 켜지지 않음'; exit 1 }
Start-Sleep 2
$wc = New-Object Net.WebClient; $wc.Proxy = $null; $wc.Encoding = [Text.Encoding]::UTF8; $h = $wc.DownloadString("http://localhost:$port/")
$t = [regex]::Match($h, "var TOKEN = '([0-9a-f]{64})'").Groups[1].Value
Say ("[새 버전] 포트 $port, " + [regex]::Match($h, '<title>([^<]+)</title>').Groups[1].Value)
$q = '/api/build/ninja?kind=profile&league=conquerorsofwraeclast&account=' + [Uri]::EscapeDataString('호린이-0101') + '&name=' + [Uri]::EscapeDataString('샤다우')
Say ("[링크 방식] " + (Call $port $t $q))
# 3) 클립보드 경로: PoB 코드를 복사하면 실행기가 화면으로 넘기는지
$c0 = (Call $port $t '/api/clip?since=0'); $seq0 = [int]([regex]::Match($c0, '"seq":(\d+)').Groups[1].Value)
Set-Clipboard -Value $code; Start-Sleep 2
$c1 = (Call $port $t "/api/clip?since=$seq0"); $seq1 = [int]([regex]::Match($c1, '"seq":(\d+)').Groups[1].Value)
$got = [regex]::Match($c1, '"text":"(eN[A-Za-z0-9_\-]+)"').Groups[1].Value
Say ("[클립보드] 번호 $seq0 → $seq1, 넘긴 코드 길이 " + $got.Length + " / 원래 " + $code.Length + " / 같음: " + ($got -eq $code))
Say ("[업데이트 확인] " + (Call $port $t '/api/update/check'))
try { Say ("[기록] " + ((Get-Content "$tmp\lad\POE2시세대시보드\logs\server.log" -Encoding UTF8 | Select-String 'Path of Building|실패|오류' | Select-Object -First 5) -join ' / ')) } catch {}
# 원래 클립보드·앱 목록 버전 되돌림
if ($clipOld) { Set-Clipboard -Value $clipOld } else { try { Set-Clipboard -Value ' ' } catch {} }
if ($regOld) { try { Set-ItemProperty -Path $regPath -Name DisplayVersion -Value $regOld } catch {} }
Say ("[화면 시험용] 실행기를 켜 둠: http://localhost:$port/  (10분 뒤 저절로 끔)")
Start-Process -FilePath $ps -WindowStyle Hidden -ArgumentList @('-NoProfile', '-Command', "Start-Sleep 600; Stop-Process -Id $($proc.Id) -Force -ErrorAction SilentlyContinue")
