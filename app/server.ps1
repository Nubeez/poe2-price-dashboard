# POE2 시세 판독기 - 내 PC 전용 중계 서버
# poe.ninja는 브라우저에서 직접 부르는 것을 막아 두었기 때문에, 이 창이 대신 받아서 화면에 넘겨 줍니다.
# 이 PC(localhost)에서만 열리고, 외부에서는 접속할 수 없습니다. 끄려면 이 창을 닫으세요.
# 실행할 때마다 새 열쇠(토큰)를 만들어 이 창이 연 대시보드 화면만 /api 를 부를 수 있게 합니다.
# -Hidden: 바탕화면 바로가기로 켤 때(검은 창 없이). 오류는 알림 창으로, 기록은 %LOCALAPPDATA%\POE2시세대시보드\logs 에 남깁니다.
param([switch]$Hidden, [int]$ReloadFrom = 0)   # -ReloadFrom: 자동 업데이트로 다시 켤 때 이전 포트. 같은 포트면 기존 화면이 스스로 새로고침하므로 새 창을 안 엶
$ErrorActionPreference = 'Stop'
$appVer = 'v0.991'   # 화면에 보이는 버전
$appBuild = 43      # 업데이트 비교용 정수(manifest.version = v<build>), 올리기만 할 것
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
# v0.80 거래소 속도: POST 할 때 '100-continue' 답을 0.35초 기다리던 것과 작은 패킷 묶어 보내기(Nagle)를 끔
[Net.ServicePointManager]::Expect100Continue = $false
[Net.ServicePointManager]::UseNagleAlgorithm = $false
# v0.82: 카카오와 맺은 연결을 닫지 않고 다시 씀 (매번 새로 연결하는 0.2~0.5초 아낌)
# v0.991: 10분 → 50초. 오래 쉰 연결은 카카오 쪽에서 말없이 끊겨 있어 거기에 보내면 한참 멈췄음 (연결 데우기는 45초마다)
[Net.ServicePointManager]::MaxServicePointIdleTime = 50000
# 프록시를 따로 쓰지 않는 PC면 프록시 자동 찾기(WPAD, 처음 요청이 1~2초 늦어질 수 있음)를 건너뜀
$noProxy = $false
try { $inet = Get-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction Stop; if ([int]$inet.ProxyEnable -ne 1 -and -not $inet.AutoConfigURL) { $noProxy = $true } } catch {}
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
function Fail([string]$msg) {
  if ($Hidden) {
    try { Add-Type -AssemblyName System.Windows.Forms; [void][System.Windows.Forms.MessageBox]::Show($msg, "POE2 시세 판독기 $appVer", 'OK', 'Warning') } catch {}
  } else { Write-Host $msg -ForegroundColor Red; Read-Host '엔터를 누르면 닫혀요' }
  exit 1
}
$htmlPath = Join-Path $root 'poe2-price.html'
if (-not (Test-Path $htmlPath)) { Fail 'poe2-price.html 파일을 찾지 못했어요. 프로그램을 다시 설치해 주세요.' }

# 이미 켜져 있으면 새로 켜지 않고 그 화면만 다시 열기
$dataDir = Join-Path $env:LOCALAPPDATA 'POE2시세대시보드'
$runFile = Join-Path $dataDir 'running.json'
if (Test-Path -LiteralPath $runFile) {
  try {
    $r = [IO.File]::ReadAllText($runFile) | ConvertFrom-Json
    $rp = [int]$r.port
    if ($rp -ge 8787 -and $rp -le 8797 -and (Get-Process -Id ([int]$r.pid) -ErrorAction SilentlyContinue)) {
      $req = [Net.WebRequest]::Create("http://localhost:$rp/"); $req.Timeout = 2000; $req.Proxy = $null
      $resp = $req.GetResponse(); $sr = New-Object IO.StreamReader($resp.GetResponseStream()); $body = $sr.ReadToEnd(); $sr.Close(); $resp.Close()
      if ($body -match 'POE2 시세 판독기') { Start-Process "http://localhost:$rp/"; exit 0 }
    }
  } catch {}
}
if (-not (Test-Path -LiteralPath $dataDir)) { New-Item -ItemType Directory -Force -Path $dataDir | Out-Null }
# 검은 창이 없으니 기록은 파일로 (로그인 값은 원래 화면에 찍지 않으므로 기록에도 남지 않음). 직전 기록 1개만 보관.
$logDir = Join-Path $dataDir 'logs'
try {
  if (-not (Test-Path -LiteralPath $logDir)) { New-Item -ItemType Directory -Force -Path $logDir | Out-Null }
  $logFile = Join-Path $logDir 'server.log'
  if (Test-Path -LiteralPath $logFile) { Move-Item -LiteralPath $logFile -Destination (Join-Path $logDir 'server.prev.log') -Force }
  Start-Transcript -Path $logFile -Force | Out-Null
} catch {}

$upstream = 'https://poe.ninja/poe2/api/economy/'
$allowed = '^(leagues|exchange/current/overview|stash/current/item/overview)$'
$cacheSec = 300
$cache = @{}

$listener = $null; $port = 0
foreach ($p in 8787..8797) {
  $l = New-Object System.Net.HttpListener
  $l.Prefixes.Add("http://localhost:$p/")
  try { $l.Start(); $listener = $l; $port = $p; break } catch { $l.Close() }
}
if (-not $listener) { Fail '8787~8797 포트를 모두 쓸 수 없어요. 예전 버전(검은 창)이 켜져 있으면 닫고 다시 실행해 주세요.' }
try { [IO.File]::WriteAllText($runFile, (@{ port = $port; pid = $PID; ver = $appVer } | ConvertTo-Json -Compress)) } catch {}

$url = "http://localhost:$port/"
$Host.UI.RawUI.WindowTitle = "POE2 시세 판독기 $appVer"
try { Set-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\POE2시세대시보드' -Name DisplayVersion -Value $appVer -ErrorAction Stop } catch {}   # 앱 목록 버전 표시를 화면 버전과 맞춤
Write-Host ''
Write-Host "  POE2 시세 판독기 $appVer 가 켜졌어요: $url" -ForegroundColor Green
Write-Host $(if ($Hidden) { '  창 없이 켜져 있어요. 끄려면 대시보드 오른쪽 위 [끄기]를 누르세요.' } else { '  이 창을 켜 둔 동안만 시세를 받아 와요. 끝나면 창을 닫거나 대시보드의 [끄기]를 누르세요.' })
Write-Host '  게임에서 아이템에 마우스를 올리고 Ctrl+C 를 누르면 대시보드에 바로 떠요.'
Write-Host ''
$rng = [Security.Cryptography.RandomNumberGenerator]::Create()
function Rand-Hex([int]$n) { $b = New-Object byte[] $n; $rng.GetBytes($b); return (-join ($b | ForEach-Object { $_.ToString('x2') })) }
$token = Rand-Hex 32   # 이번 실행 전용 열쇠. 대시보드 화면에만 심어서 넘겨 줌
$htmlText = ([IO.File]::ReadAllText($htmlPath, [Text.Encoding]::UTF8)).Replace('__POE2_TOKEN__', $token)   # v0.86: 저장 자료는 화면을 줄 때마다 넣음(Page-Bytes)
if ($ReloadFrom -ne $port) { Start-Process $url }

function Send($ctx, [int]$code, [string]$type, [byte[]]$bytes) {
  $res = $ctx.Response
  $res.StatusCode = $code
  $res.ContentType = $type
  $res.Headers.Add('Cache-Control', 'no-store')
  $res.Headers.Add('X-Content-Type-Options', 'nosniff')
  $res.Headers.Add('X-Frame-Options', 'DENY')
  $res.Headers.Add('Referrer-Policy', 'no-referrer')
  $res.ContentLength64 = $bytes.Length
  $res.OutputStream.Write($bytes, 0, $bytes.Length)
  $res.OutputStream.Close()
}
$utf8 = New-Object System.Text.UTF8Encoding($false)


# ---------- 카카오 거래소 (각자 본인 로그인 쿠키 사용) ----------
# 로그인 값은 프로그램 폴더가 아니라 내 Windows 계정 전용 폴더(%LOCALAPPDATA%\POE2시세대시보드)에만 저장합니다.
# Windows 계정 암호화(DPAPI, 이 프로그램 전용 추가 열쇠 포함)로 잠그고, 그 폴더와 파일은 내 계정만 열 수 있게 권한을 잠급니다.
# 30일이 지나면 지웁니다. '로그인 기억 안 함'이면 파일 없이 이 창이 켜져 있는 동안만 메모리에 둡니다.
# poe.kakaogames.com 으로만 보내고, 화면·검은 창·오류 메시지에 다시 보여 주지 않습니다.
Add-Type -AssemblyName System.Security
$dataDir = Join-Path $env:LOCALAPPDATA 'POE2시세대시보드'
$sessFile = Join-Path $dataDir 'kakao_session.dat'
$oldSessFile = Join-Path $root 'kakao_session.dat'   # v5까지 쓰던 자리 (켤 때 옮기고 지움)
$sessDays = 30
$memSess = $null
# v0.86 저장 자료(착용 장비·빌드 목표·내 캐릭터 수치 등)를 이 PC 파일에도 남김.
# 브라우저 저장 공간은 주소(포트)마다 따로라서, 업데이트로 다시 켜질 때 포트가 바뀌면 안 보이던 문제를 막음.
$storeFile = Join-Path $dataDir 'saved.json'
$storeKeyRe = '^poe2price\.[A-Za-z0-9_.]{1,40}$'
$store = @{}
try {
  if (Test-Path -LiteralPath $storeFile) {
    $so = [IO.File]::ReadAllText($storeFile, [Text.Encoding]::UTF8) | ConvertFrom-Json
    foreach ($sp in $so.PSObject.Properties) { if ($sp.Name -cmatch $storeKeyRe -and $sp.Value -is [string]) { $store[$sp.Name] = $sp.Value } }
  }
} catch { Write-Host '  저장 자료 파일(saved.json)을 읽지 못했어요. 이 브라우저에 남은 저장분을 씁니다.' -ForegroundColor Yellow }
function Save-Store {
  if (-not (Test-Path -LiteralPath $dataDir)) { New-Item -ItemType Directory -Force -Path $dataDir | Out-Null }
  $tmp = $storeFile + '.tmp'
  [IO.File]::WriteAllText($tmp, (ConvertTo-Json $store -Compress), (New-Object System.Text.UTF8Encoding($false)))
  if (Test-Path -LiteralPath $storeFile) { Copy-Item -LiteralPath $storeFile -Destination ($storeFile + '.bak') -Force }
  Move-Item -LiteralPath $tmp -Destination $storeFile -Force
}
function Page-Bytes {
  $js = '{}'
  if ($store.Count -gt 0) { $js = ConvertTo-Json $store -Compress }
  $b64 = [Convert]::ToBase64String((New-Object System.Text.UTF8Encoding($false)).GetBytes($js))
  return ,((New-Object System.Text.UTF8Encoding($false)).GetBytes($htmlText.Replace('__POE2_STORE__', $b64)))
}
$knownSecrets = @()
$entConst = 'POE2-price-dashboard/kakao-session/v2'
$tradeBase = 'https://poe.kakaogames.com/api/trade2/'
$trade = @{ blockedUntil = [datetime]::MinValue; lowUntil = [datetime]::MinValue; lastSearch = [datetime]::MinValue; lastFetch = [datetime]::MinValue; cache = @{} }

# 쿠키 값이 글자에 섞여 있으면 **** 로 가리기 (오류 메시지·검은 창 출력용)
function Mask([string]$s) {
  if (-not $s) { return $s }
  foreach ($v in $script:knownSecrets) { if ($v) { $s = $s.Replace($v, '****') } }
  return ($s -replace '(?i)(cookie\s*[:=]\s*)[^\r\n]+', '$1****' -replace '(?i)(POESESSID\s*=\s*)[^;\s]+', '$1****')
}
function Remember-Secret([string]$cookie) {
  foreach ($part in ($cookie -split ';\s*')) {
    $i = $part.IndexOf('=')
    if ($i -gt 0) { $v = $part.Substring($i + 1); if ($v.Length -ge 6 -and $script:knownSecrets -notcontains $v) { $script:knownSecrets += $v } }
  }
}
# 내 Windows 계정만 열 수 있게 (상위 폴더 권한 상속을 끊고 나만 허용)
function Lock-Path([string]$p) {
  try {
    $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User
    $item = Get-Item -LiteralPath $p -Force
    if ($item.PSIsContainer) {
      $acl = New-Object Security.AccessControl.DirectorySecurity
      $rule = New-Object Security.AccessControl.FileSystemAccessRule($sid, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow')
    } else {
      $acl = New-Object Security.AccessControl.FileSecurity
      $rule = New-Object Security.AccessControl.FileSystemAccessRule($sid, 'FullControl', 'Allow')
    }
    $acl.SetAccessRuleProtection($true, $false)
    $acl.AddAccessRule($rule)
    try { $item.SetAccessControl($acl) } catch { Set-Acl -LiteralPath $p -AclObject $acl -ErrorAction Stop }
    return $true
  } catch {
    Write-Host ("  권한 잠그기 실패 ({0}): {1}" -f (Split-Path $p -Leaf), (Mask $_.Exception.Message)) -ForegroundColor Yellow
    return $false
  }
}
function Ensure-DataDir {
  if (-not (Test-Path -LiteralPath $dataDir)) { New-Item -ItemType Directory -Force -Path $dataDir | Out-Null }
  [void](Lock-Path $dataDir)
}
function Ent([byte[]]$salt) { return [byte[]]([Text.Encoding]::UTF8.GetBytes($entConst) + $salt) }
function Remove-SessionFiles {
  foreach ($f in @($sessFile, $oldSessFile)) { if (Test-Path -LiteralPath $f) { try { Remove-Item -LiteralPath $f -Force -ErrorAction Stop } catch {} } }
}
function Load-Session {
  if ($script:memSess) { return $script:memSess }
  if (-not (Test-Path -LiteralPath $sessFile)) { return $null }
  try {
    $o = [IO.File]::ReadAllText($sessFile) | ConvertFrom-Json
    $saved = [DateTimeOffset]::FromUnixTimeSeconds([int64]$o.savedAt)
    if (([DateTimeOffset]::UtcNow - $saved).TotalDays -gt $sessDays) {
      Remove-SessionFiles
      Write-Host ("  저장된 카카오 로그인이 {0}일이 지나 지웠어요. 다시 로그인해 주세요." -f $sessDays) -ForegroundColor Yellow
      return $null
    }
    $salt = [Convert]::FromBase64String([string]$o.s)
    $raw = [Security.Cryptography.ProtectedData]::Unprotect([Convert]::FromBase64String([string]$o.c), (Ent $salt), [Security.Cryptography.DataProtectionScope]::CurrentUser)
    $c = [Text.Encoding]::UTF8.GetString($raw)
    Remember-Secret $c
    return @{ cookie = $c; ua = [string]$o.ua; saved = $saved; mem = $false }
  } catch { return $null }
}
function Save-Session([string]$cookie, [string]$ua, [bool]$remember) {
  Remember-Secret $cookie
  if (-not $remember) {
    $script:memSess = @{ cookie = $cookie; ua = $ua; mem = $true }
    Remove-SessionFiles
    return 'memory'
  }
  $script:memSess = $null
  Ensure-DataDir
  $salt = New-Object byte[] 16; $rng.GetBytes($salt)
  $enc = [Security.Cryptography.ProtectedData]::Protect([Text.Encoding]::UTF8.GetBytes($cookie), (Ent $salt), [Security.Cryptography.DataProtectionScope]::CurrentUser)
  $json = (@{ v = 2; s = [Convert]::ToBase64String($salt); c = [Convert]::ToBase64String($enc); ua = $ua; savedAt = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() } | ConvertTo-Json -Compress)
  [IO.File]::WriteAllText($sessFile, $json)
  [void](Lock-Path $sessFile)
  return 'file'
}
function Session-Info {
  $s = Load-Session
  if (-not $s) { return @{ set = $false } }
  if ($s.mem) { return @{ set = $true; remember = $false } }
  return @{ set = $true; remember = $true; expires = $s.saved.AddDays($sessDays).ToLocalTime().ToString('yyyy-MM-dd') }
}
# 붙여넣은 글자에서 쿠키만 골라내기: "cookie: a=b; c=d" / 개발자도구 쿠키 표(탭 구분) / 값 하나(POESESSID로 간주)
$cookieSkip = '^(_ga|_gid|_gat|_gcl|_fbp|_fbc|wcs_bt|_ym|amp_|AMP_|_hj|_clck|_clsk|__utm)'   # 분석용 쿠키는 빼기
function Clean-Cookie([string]$raw) {
  $t = $raw.Trim() -replace '^(?i)cookie\s*:\s*', ''
  $pairs = [ordered]@{}
  if ($t -match "`t") {
    foreach ($line in ($t -split "`r?`n")) { $cols = $line -split "`t"; if ($cols.Count -ge 2 -and $cols[0].Trim() -and $cols[1].Trim()) { $pairs[$cols[0].Trim()] = $cols[1].Trim() } }
  } elseif ($t -match '=') {
    foreach ($part in ($t -split ';')) { $i = $part.IndexOf('='); if ($i -gt 0) { $pairs[$part.Substring(0, $i).Trim()] = $part.Substring($i + 1).Trim() } }
  } elseif ($t -match '^[A-Za-z0-9%._\-]{16,}$') { $pairs['POESESSID'] = $t }
  $keep = @(); foreach ($k in $pairs.Keys) { if ($k -notmatch $cookieSkip -and $k -match '^[\w.\-]+$' -and $pairs[$k] -notmatch '[\r\n;]') { $keep += ($k + '=' + $pairs[$k]) } }
  return ($keep -join '; ')
}

function Apply-RateHeaders($h, [int]$code) {
  $now = Get-Date
  foreach ($kind in @('Ip', 'Account')) {
    $rules = [string]$h["X-Rate-Limit-$kind"]; $state = [string]$h["X-Rate-Limit-$kind-State"]
    if (-not $rules -or -not $state) { continue }
    $r = $rules.Split(','); $st = $state.Split(',')
    for ($i = 0; $i -lt [Math]::Min($r.Count, $st.Count); $i++) {
      $a = $r[$i].Split(':'); $b = $st[$i].Split(':')
      if ($a.Count -lt 3 -or $b.Count -lt 3) { continue }
      $max = [int]$a[0]; $period = [int]$a[1]; $cur = [int]$b[0]; $restricted = [int]$b[2]
      $until = $null
      if ($restricted -gt 0) { $until = $now.AddSeconds($restricted) }
      elseif ($cur -ge $max) { $until = $now.AddSeconds($period) }   # 한도에 닿았으면 그 구간이 끝날 때까지 쉼 (v0.81: 한 번 더 쓸 수 있을 때 미리 멈추던 것 고침)
      if ($until -and $until -gt $trade.blockedUntil) { $trade.blockedUntil = $until }
      # v0.83: 남은 횟수가 2번 이하면 '비싼 옵션' 검색(뒤에서 도는 것)은 그 구간 동안 쉬어서 다음 Ctrl+C 몫을 남겨 둠
      if ($cur -ge $max - 2) { $lu = $now.AddSeconds($period); if ($lu -gt $trade.lowUntil) { $trade.lowUntil = $lu } }
    }
  }
  if ($code -eq 429) {
    $ra = 0; [void][int]::TryParse([string]$h['Retry-After'], [ref]$ra); if ($ra -le 0) { $ra = 60 }
    $u = $now.AddSeconds($ra); if ($u -gt $trade.blockedUntil) { $trade.blockedUntil = $u }
  }
}

# v0.97 검색 취소: 대시보드 [지우기](/api/trade/cancel) 또는 검색 중 새 아이템 Ctrl+C → 기다리던 거래소 요청을 바로 끊음.
# 검색할 때만 켜짐($tradeSeq >= 0). 로그인 확인·옵션 목록 받기는 취소하지 않음.
# 화면은 검색마다 번호(rid)를 붙이고, 취소할 땐 '이 번호까지'를 보냄 → 취소보다 늦게 시작한 새 검색은 안 끊김
$tradeSeq = -1; $tradeCancel = $false; $curRid = 0; $cancelRid = 0
function Trade-Cancelled { return ($script:tradeSeq -ge 0 -and (($script:curRid -gt 0 -and $script:cancelRid -ge $script:curRid) -or $script:clipSeq -ne $script:tradeSeq)) }
function Cancel-Upto($ctx) { $b = Read-Body $ctx; $r = 0; if ($b) { [void][long]::TryParse([string]$b.rid, [ref]$r) }; if ($r -gt $script:cancelRid) { $script:cancelRid = $r } }
# 거래소를 기다리는 동안 들어온 대시보드 요청: 가벼운 것(취소, 새 복사 기다리기)은 바로 처리하고,
# 나머지(저장·시세 등)는 줄에 세워 두었다가 검색이 끝난 뒤 순서대로 처리 → 앞에 다른 요청이 있어도 취소가 묻히지 않음
$deferred = New-Object System.Collections.ArrayList
function Side-Requests {
  for ($n = 0; $n -lt 20; $n++) {
    $p = $script:pending
    if (-not $p -or -not $p.IsCompleted -or $p.IsFaulted) { return }
    $ctx = $p.Result
    $script:pending = $listener.GetContextAsync()
    $path = $ctx.Request.Url.AbsolutePath
    if (-not ($path -eq '/api/clip' -or ($path -eq '/api/trade/cancel' -and $ctx.Request.HttpMethod -eq 'POST'))) { [void]$deferred.Add($ctx); continue }
    if (-not (Host-Ok $ctx) -or -not (Is-OwnPage $ctx)) { Send $ctx 403 'application/json; charset=utf-8' $utf8.GetBytes('{"ok":false,"error":"token"}'); continue }
    $script:lastActive = Get-Date
    if ($path -eq '/api/clip') { Clip-Request $ctx }
    else { Cancel-Upto $ctx; $script:tradeCancel = $true; Send $ctx 200 'application/json; charset=utf-8' $utf8.GetBytes('{"ok":true}') }
  }
}

function Trade-Call([string]$method, [string]$url, [string]$body, $sess) {
  # 거래소 검색끼리는 0.3초 이상(v0.99), 매물 받기(fetch)끼리는 0.25초 이상 띄움. 거래소가 알려 주는 한도는 따로 지킴(Apply-RateHeaders).
  # 기다리는 동안에도 Ctrl+C 는 계속 받아서 화면에 넘김 (v0.79)
  $isFetch = $url.Contains('/fetch/')
  $prev = $(if ($isFetch) { $trade.lastFetch } else { $trade.lastSearch })
  $until = $prev.AddMilliseconds($(if ($isFetch) { 250 } else { 300 }))   # v0.99: 검색 간격 1.5초 → 0.3초 (실제 한도는 거래소가 알려 주는 값으로 지킴, 뒤에서 도는 검색은 Low-Ready가 1.5초 유지)
  while ((Get-Date) -lt $until) { Poll-Clip; Side-Requests; if (Trade-Cancelled) { throw (New-Object OperationCanceledException '검색 취소') }; Start-Sleep -Milliseconds 40 }
  Poll-Clip
  # v0.94: 카카오가 느릴 때(요청 하나에 20초 넘게 걸림) 15초에 끊던 것을 45초까지 기다림.
  # 기다리는 동안에도 Ctrl+C 는 계속 받음. 오래 쉰 연결을 카카오가 먼저 끊어 둔 경우(유지되어야 할 연결…)엔 새 연결로 한 번 더.
  $waitMs = 45000
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $resp = $null
  for ($try = 0; $try -lt 2 -and -not $resp; $try++) {
    $req = [System.Net.HttpWebRequest]::Create($url)
    $req.Method = $method; $req.Timeout = $waitMs; $req.ReadWriteTimeout = $waitMs; $req.AllowAutoRedirect = $false
    if ($noProxy) { $req.Proxy = $null }
    $req.KeepAlive = $true
    if ($try -gt 0) { $req.ConnectionGroupName = 'retry' + [DateTime]::Now.Ticks }   # 묵은 연결 말고 새 연결
    try { $req.ServicePoint.SetTcpKeepAlive($true, 30000, 5000) } catch {}
    $req.UserAgent = $(if ($sess.ua) { $sess.ua } else { 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)' })
    $req.Accept = 'application/json'
    $req.Referer = 'https://poe.kakaogames.com/trade2'
    $req.Headers.Add('Origin', 'https://poe.kakaogames.com')
    $req.Headers.Add('X-Requested-With', 'XMLHttpRequest')
    if ($sess.cookie) { $req.Headers.Add('Cookie', $sess.cookie) }
    $req.AutomaticDecompression = [System.Net.DecompressionMethods]::GZip -bor [System.Net.DecompressionMethods]::Deflate
    if ($isFetch) { $trade.lastFetch = Get-Date } else { $trade.lastSearch = Get-Date }
    $t0 = $sw.ElapsedMilliseconds
    $wex = $null
    try {
      if ($body) {
        $bytes = [Text.Encoding]::UTF8.GetBytes($body)
        $req.ContentType = 'application/json'; $req.ContentLength = $bytes.Length
        # v0.991: 보내는 단계(연결 잡기)도 기다리는 동안 Ctrl+C·취소를 받고, 8초 넘게 연결이 안 잡히면 묵은 연결로 보고 새 연결로 다시
        #       (예전엔 여기서 최대 45초 동안 대시보드 전체가 멈췄음)
        $st0 = $req.GetRequestStreamAsync()
        while (-not $st0.AsyncWaitHandle.WaitOne(40)) {
          Poll-Clip; Side-Requests
          if (Trade-Cancelled) { try { $req.Abort() } catch {}; throw (New-Object OperationCanceledException '검색 취소') }
          if ($sw.ElapsedMilliseconds - $t0 -gt 8000) { try { $req.Abort() } catch {}; throw (New-Object System.Net.WebException('연결이 8초 동안 안 잡힘', [System.Net.WebExceptionStatus]::ConnectFailure)) }
        }
        if ($st0.IsFaulted) { throw $st0.Exception.InnerException }
        $rs = $st0.Result; $rs.Write($bytes, 0, $bytes.Length); $rs.Close()
      }
      $task = $req.GetResponseAsync()
      while (-not $task.AsyncWaitHandle.WaitOne(40)) {
        Poll-Clip; Side-Requests
        if (Trade-Cancelled) { try { $req.Abort() } catch {}; throw (New-Object OperationCanceledException '검색 취소') }   # v0.97 [지우기]·새 아이템이면 기다리던 요청을 끊음
        if ($sw.ElapsedMilliseconds - $t0 -gt $waitMs) { try { $req.Abort() } catch {}; throw (New-Object TimeoutException ('카카오 거래소가 {0}초 넘게 답하지 않았어요 (지금 거래소가 많이 느려요)' -f ($waitMs / 1000))) }
      }
      if ($task.IsFaulted) { $ie = $task.Exception.InnerException; if ($ie -is [System.Net.WebException]) { $wex = $ie } else { throw $ie } }
      else { $resp = $task.Result }
    } catch [System.Net.WebException] { $wex = $_.Exception }
    if ($wex) {
      if ($wex.Response) { $resp = $wex.Response; break }
      $st = [string]$wex.Status
      if ($try -eq 0 -and $st -in @('KeepAliveFailure', 'ConnectionClosed', 'ReceiveFailure', 'SendFailure', 'PipelineFailure', 'ConnectFailure', 'RequestCanceled')) {
        Write-Host ("  [{0:HH:mm:ss}] 거래소 연결이 끊겨 있어 새로 연결해 다시 보냄 ({1})" -f (Get-Date), $st) -ForegroundColor DarkYellow
        continue
      }
      if ($st -eq 'Timeout') { throw (New-Object TimeoutException ('카카오 거래소가 {0}초 넘게 답하지 않았어요 (지금 거래소가 많이 느려요)' -f ($waitMs / 1000))) }
      throw $wex
    }
  }
  try {
    $code = [int]$resp.StatusCode
    $sr = New-Object IO.StreamReader($resp.GetResponseStream(), [Text.Encoding]::UTF8); $text = $sr.ReadToEnd(); $sr.Close()
    Apply-RateHeaders $resp.Headers $code
    $script:lastNetMs = [int]$sw.ElapsedMilliseconds
    return @{ code = $code; text = $text; ctype = [string]$resp.ContentType; location = [string]$resp.Headers['Location']; cf = ([string]$resp.Headers['cf-mitigated'] -eq 'challenge') }
  } finally { $resp.Close(); Poll-Clip }
}

# 응답 → 오류 종류 (auth: 로그인 풀림 / blocked: 보안 확인 화면 / rate: 요청 제한 / upstream: 기타)
function Trade-Error($r) {
  if ($r.code -eq 429) { return 'rate' }
  if ($r.cf -or $r.text -match 'challenge-platform|cf-chl|Just a moment|Performing security verification') { return 'blocked' }   # Cloudflare 보안 확인
  if ($r.code -ge 300 -and $r.code -lt 400) { return 'auth' }
  if ($r.ctype -notmatch 'json') { if ($r.text -match 'login|kakao') { return 'auth' } return 'blocked' }
  if ($r.code -eq 401 -or $r.code -eq 403) { return 'auth' }
  if ($r.code -ne 200) { return 'upstream' }
  return $null
}
function Err-Json([string]$kind, [string]$msg) {
  $o = @{ ok = $false; error = $kind }
  if ($msg) { $o.message = (Mask $msg) }
  if ($kind -eq 'rate') { $o.retryAfter = [int][Math]::Ceiling([Math]::Max(1, ($trade.blockedUntil - (Get-Date)).TotalSeconds)) }
  return ($o | ConvertTo-Json -Compress)
}

# 자동 업데이트: 공개 저장소의 manifest.json(버전·파일별 SHA-256)을 보고, 확인을 누르면 파일만 바꾼 뒤 다시 켬
$updBase = 'https://raw.githubusercontent.com/Nubeez/poe2-price-dashboard/main/'
$updFiles = @('poe2-price.html', 'server.ps1', 'stop.ps1', '사용법.txt', 'app.ico')
function Ver-Num([string]$v) { $m = [regex]::Match([string]$v, '^v?(\d{1,4})$'); if ($m.Success) { return [int]$m.Groups[1].Value }; return -1 }
function Upd-Get([string]$rel) {
  $wc = New-Object System.Net.WebClient
  try {
    $wc.Headers.Add('User-Agent', 'poe2-price-dashboard/1.0 (personal local tool)')
    $wc.Headers.Add('Cache-Control', 'no-cache')
    return ,$wc.DownloadData($updBase + $rel + '?t=' + [DateTime]::UtcNow.Ticks)
  } finally { $wc.Dispose() }
}
function Upd-Manifest {
  $m = $utf8.GetString((Upd-Get 'manifest.json')) | ConvertFrom-Json
  if ((Ver-Num $m.version) -lt 0 -or -not $m.files) { throw '업데이트 정보 형식이 달라요' }
  return $m
}
function Upd-Label($m) { if ($m.label) { return [string]$m.label }; return [string]$m.version }
function Upd-Check {
  $m = Upd-Manifest
  $o = @{ ok = $true; current = $appVer; latest = (Upd-Label $m); newer = ((Ver-Num $m.version) -gt $appBuild); notes = [string]$m.notes }
  return ($o | ConvertTo-Json -Compress)
}
function Upd-Apply {
  $m = Upd-Manifest
  if ((Ver-Num $m.version) -le $appBuild) { return (@{ ok = $false; error = 'latest' } | ConvertTo-Json -Compress) }
  $stage = Join-Path $root '_update'
  if (Test-Path -LiteralPath $stage) { Remove-Item -LiteralPath $stage -Recurse -Force }
  New-Item -ItemType Directory -Force -Path $stage | Out-Null
  $sha = [Security.Cryptography.SHA256]::Create()
  $names = @()
  foreach ($f in $m.files) {
    $name = [string]$f.name; $rel = [string]$f.path
    if ($updFiles -notcontains $name) { throw ('허용되지 않은 파일: ' + $name) }
    if ($rel -notmatch '^[A-Za-z0-9_\-./]{1,120}$' -or $rel.Contains('..')) { throw ('잘못된 경로: ' + $rel) }
    $bytes = Upd-Get $rel
    $hex = -join ($sha.ComputeHash($bytes) | ForEach-Object { $_.ToString('x2') })
    if ($hex -ne ([string]$f.sha256).ToLower() -or $bytes.Length -ne [int64]$f.size) { throw ('파일 확인 실패(내려받다 깨짐): ' + $name) }
    [IO.File]::WriteAllBytes((Join-Path $stage $name), $bytes)
    $names += $name
  }
  if ($names -notcontains 'server.ps1' -and $names -notcontains 'poe2-price.html') { throw '업데이트 파일이 비어 있어요' }
  # 지금 파일은 _backup\<지금 버전> 에 보관하고 새 파일로 교체
  $bak = Join-Path (Join-Path $root '_backup') $appVer
  New-Item -ItemType Directory -Force -Path $bak | Out-Null
  foreach ($n in $names) { $cur = Join-Path $root $n; if (Test-Path -LiteralPath $cur) { Copy-Item -LiteralPath $cur -Destination (Join-Path $bak $n) -Force } }
  foreach ($n in $names) { Copy-Item -LiteralPath (Join-Path $stage $n) -Destination (Join-Path $root $n) -Force }
  Remove-Item -LiteralPath $stage -Recurse -Force
  try { Set-ItemProperty -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\POE2시세대시보드' -Name DisplayVersion -Value (Upd-Label $m) -ErrorAction Stop } catch {}   # 앱 목록의 버전 표시
  Write-Host ("  [{0:HH:mm:ss}] {1} → {2} 업데이트 완료 (이전 파일: {3})" -f (Get-Date), $appVer, (Upd-Label $m), $bak) -ForegroundColor Green
  return (@{ ok = $true; latest = (Upd-Label $m) } | ConvertTo-Json -Compress)
}
function Upd-Restart {
  $sp = (Join-Path $root 'server.ps1').Replace("'", "''")
  $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
  Start-Process -FilePath $ps -WindowStyle Hidden -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-Command', "Start-Sleep -Seconds 2; & '$sp' -Hidden -ReloadFrom $port")
}

# 빌드 목표 장비: poe.ninja 캐릭터 장비. 캐릭터 페이지에서 데이터 버전을 읽은 뒤 장비 JSON을 그대로 넘김(화면에서 필요한 것만 씀)
$ninjaChar = @{}
# poe.ninja가 프로그램 직접 접속을 403으로 막을 때(브라우저만 허용): 우회하지 않고, 사용자가 브라우저로 열어 복사해 오게 그 주소를 돌려줌
function Is-403($e) { $we = $e; while ($we -and -not ($we -is [System.Net.WebException])) { $we = $we.InnerException }; return [bool]($we -and $we.Response -and [int]$we.Response.StatusCode -eq 403) }
function Blocked-Json([string]$open) { return (@{ ok = $false; error = 'blocked'; open = $open } | ConvertTo-Json -Compress) }
function Ninja-Character([string]$kind, [string]$lg, [string]$ac, [string]$nm) {
  $key = "$kind|$lg|$ac|$nm"
  $hit = $ninjaChar[$key]
  if ($hit -and ((Get-Date) - $hit.t).TotalSeconds -lt 600) { return ,$hit.b }
  $esc = { param($v) [Uri]::EscapeDataString($v) }
  $wc = New-Object System.Net.WebClient
  try {
    $wc.Encoding = [Text.Encoding]::UTF8
    $wc.Headers.Add('User-Agent', 'poe2-price-dashboard/1.0 (personal local tool)')
    if ($kind -eq 'profile') {
      # 프로필(공개 프로필) 캐릭터: model/1 = 최신, 없으면 model/0
      $wc.Headers.Add('Accept', 'application/json')
      $pre = 'https://poe.ninja/api/protected/characters/poe2/profile/characters/' + (& $esc $ac) + '/' + $lg + '/' + (& $esc $nm) + '/model/'
      $bytes = $null
      foreach ($mdl in @('1', '0')) {
        try { $b = $wc.DownloadData($pre + $mdl) } catch { if (Is-403 $_.Exception) { return ,$utf8.GetBytes((Blocked-Json ($pre + '1'))) }; throw }
        if ($utf8.GetString($b, 0, [Math]::Min(60, $b.Length)) -match '"type"\s*:\s*"found"') { $bytes = $b; break }
      }
      if (-not $bytes) { return ,$utf8.GetBytes((Err-Json 'notfetched')) }
      $ninjaChar[$key] = @{ t = Get-Date; b = $bytes }
      Write-Host ("  [{0:HH:mm:ss}] 프로필 장비 받음 {1}" -f (Get-Date), $nm)
      return ,$bytes
    }
    $page = $null
    try { $page = $wc.DownloadString('https://poe.ninja/poe2/builds/' + $lg + '/character/' + (& $esc $ac) + '/' + (& $esc $nm)) }
    catch {
      $we = $_.Exception; while ($we -and -not ($we -is [System.Net.WebException])) { $we = $we.InnerException }
      if ($we -and $we.Response -and [int]$we.Response.StatusCode -eq 404) { return ,$utf8.GetBytes((Err-Json 'notfound')) }
      if (Is-403 $_.Exception) { return ,$utf8.GetBytes((Blocked-Json '')) }
      throw
    }
    $mv = [regex]::Match($page, 'version(?:&quot;|")\s*:\s*\[0,\s*(?:&quot;|")([0-9a-f]{16,128})(?:&quot;|")')
    $ms = [regex]::Match($page, 'snapshotName(?:&quot;|")\s*:\s*\[0,\s*(?:&quot;|")([a-z0-9-]{1,60})(?:&quot;|")')
    if (-not $mv.Success -or -not $ms.Success) { return ,$utf8.GetBytes((Err-Json 'format')) }
    $wc.Headers.Clear()
    $wc.Headers.Add('User-Agent', 'poe2-price-dashboard/1.0 (personal local tool)')
    $wc.Headers.Add('Accept', 'application/json')
    $api = 'https://poe.ninja/api/protected/characters/poe2/builds/' + $mv.Groups[1].Value + '/character?account=' + (& $esc $ac) + '&name=' + (& $esc $nm) + '&overview=' + $ms.Groups[1].Value + '&timeMachine='
    try { $bytes = $wc.DownloadData($api) } catch { if (Is-403 $_.Exception) { return ,$utf8.GetBytes((Blocked-Json $api)) }; throw }
    $ninjaChar[$key] = @{ t = Get-Date; b = $bytes }
    Write-Host ("  [{0:HH:mm:ss}] 빌드 장비 받음 {1}" -f (Get-Date), $nm)
    return ,$bytes
  } finally { $wc.Dispose() }
}

# v0.81: 한도 때문에 10초 이하로 쉬어야 하면 오류를 띄우지 않고 기다렸다가 이어서 검색함.
# 기다리는 동안 새 아이템을 복사하면 이 검색은 그만둠(한도를 아끼려고). 더 길게 쉬어야 하면 지금처럼 '잠시 쉬는 중'을 알림.
$rateStale = $false
function Wait-Rate {
  $script:rateStale = $false
  $left = ($trade.blockedUntil - (Get-Date)).TotalSeconds
  if ($left -le 0) { return $true }
  if ($left -gt 10) { return $false }
  $seq0 = $script:clipSeq
  while ((Get-Date) -lt $trade.blockedUntil) {
    Poll-Clip
    if ($script:clipSeq -ne $seq0) { $script:rateStale = $true; return $false }
    Start-Sleep -Milliseconds 50
  }
  return $true
}
# v0.83: '비싼 옵션' 검색은 뒤에서 조용히 도는 것이라 양보함. 간격을 여기서 기다리다가 새 Ctrl+C 가 오거나
# 요청 한도가 빠듯하면 바로 그만둠 (내 템 검색이 이것 때문에 늦어지지 않게)
function Low-Ready([string]$kind, [int]$seq0) {
  $prev = $(if ($kind -eq 'fetch') { $trade.lastFetch } else { $trade.lastSearch })
  $until = $prev.AddMilliseconds($(if ($kind -eq 'fetch') { 250 } else { 1500 }))
  while ((Get-Date) -lt $until) { Poll-Clip; if ($script:clipSeq -ne $seq0) { return $false }; Start-Sleep -Milliseconds 40 }
  Poll-Clip
  $now = Get-Date
  return ($script:clipSeq -eq $seq0 -and $now -ge $trade.blockedUntil -and $now -ge $trade.lowUntil)
}
# v0.95: 카카오 매물 옵션은 글자 대신 {description, domain, hash, mods} 묶음으로 올 때가 있음 → 설명 글만 꺼냄
function Mod-Text($s) {
  if ($s -is [string]) { return $s }
  if ($s.description) { return [string]$s.description }
  if ($s.text) { return [string]$s.text }
  return [string]$s
}
function Trade-Search([string]$league, [string]$q, [bool]$fetchListings, $sessIn, [bool]$low = $false, [bool]$noMods = $false) {
  $sess = $(if ($sessIn) { $sessIn } else { Load-Session })
  if (-not $sess -or -not $sess.cookie) { return (Err-Json 'nosession') }
  $key = $league + '|' + $q + '|' + $fetchListings + '|' + $low + '|' + $noMods
  $hit = $(if ($sessIn) { $null } else { $trade.cache[$key] })   # 로그인 확인은 항상 새로 물어봄
  if ($hit -and ((Get-Date) - $hit.t).TotalSeconds -lt 60) { return $hit.json }   # 같은 검색은 60초 동안 다시 쓰기
  $swAll = [Diagnostics.Stopwatch]::StartNew(); $msS = 0; $msF = 0
  $seq0 = $script:clipSeq
  $script:tradeCancel = $false; $script:tradeSeq = $(if ($sessIn) { -1 } else { $seq0 })   # 로그인 확인 검색은 취소하지 않음
  if ($sessIn) { $rid0 = $script:curRid; $script:curRid = 0 }
  try { return (Trade-Search-Run $league $q $fetchListings $sess $low $noMods $key $sessIn $swAll $seq0) }
  catch [OperationCanceledException] { Write-Host ("  [{0:HH:mm:ss}] 거래소 검색 취소 ({1})" -f (Get-Date), $(if ($script:curRid -gt 0 -and $script:cancelRid -ge $script:curRid) { '지우기 또는 다른 템 검색' } else { '새 아이템 복사' })) -ForegroundColor DarkGray; return '{"ok":false,"error":"stale"}' }
  finally { $script:tradeSeq = -1; $script:tradeCancel = $false; if ($sessIn) { $script:curRid = $rid0 } else { $script:curRid = 0 } }
}
function Trade-Search-Run([string]$league, [string]$q, [bool]$fetchListings, $sess, [bool]$low, [bool]$noMods, [string]$key, $sessIn, $swAll, [int]$seq0) {
  $msS = 0; $msF = 0
  if ($low) { if (-not (Low-Ready 'search' $seq0)) { return '{"ok":false,"error":"busy"}' } }
  elseif (-not (Wait-Rate)) { if ($script:rateStale) { return '{"ok":false,"error":"stale"}' }; return (Err-Json 'rate') }
  $r = Trade-Call 'POST' ($tradeBase + 'search/poe2/' + [Uri]::EscapeDataString($league)) $q $sess
  $msS = $script:lastNetMs
  $e = Trade-Error $r
  if ($e) { if ($e -eq 'auth') { $script:kakaoOk = $false }; $m = $null; try { $m = ($r.text | ConvertFrom-Json).error.message } catch {}; return (Err-Json $e $m) }
  $script:kakaoOk = $true
  $sr = $r.text | ConvertFrom-Json
  $ids = @($sr.result | Select-Object -First 10)
  $listings = @()
  if ($fetchListings -and $ids.Count -gt 0) {
    if ($low) { if (-not (Low-Ready 'fetch' $seq0)) { return '{"ok":false,"error":"busy"}' } }
    elseif (-not (Wait-Rate)) { if ($script:rateStale) { return '{"ok":false,"error":"stale"}' }; return (Err-Json 'rate') }
    $f = Trade-Call 'GET' ($tradeBase + 'fetch/' + ($ids -join ',') + '?query=' + $sr.id + '&realm=poe2') $null $sess
    $msF = $script:lastNetMs
    $e = Trade-Error $f
    if ($e) { return (Err-Json $e) }
    foreach ($x in @(($f.text | ConvertFrom-Json).result)) {
      if (-not $x -or -not $x.listing) { continue }
      $one = @{ amount = $x.listing.price.amount; currency = [string]$x.listing.price.currency; account = [string]$x.listing.account.name
        indexed = [string]$x.listing.indexed; corrupted = [bool]$x.item.corrupted; ilvl = $x.item.ilvl
        fee = $x.listing.fee; afk = ([string]$x.listing.account.online.status -eq 'afk') }   # v0.93 fee(골드 수수료)가 있으면 상점 즉시 구매 매물
      if ($low -and -not $noMods) {   # v0.83: 비싼 매물의 옵션 글 (명시·분열·모독·제작 옵션만, 고정 옵션·룬은 뺌)
        $mods = @()
        foreach ($fld in @('explicitMods', 'fracturedMods', 'desecratedMods', 'craftedMods')) {
          foreach ($s in @($x.item.$fld)) {
            if (-not $s -or $mods.Count -ge 16) { continue }
            $t = Mod-Text $s; if ($t.Length -gt 200) { $t = $t.Substring(0, 200) }
            $mods += $t
          }
        }
        $one.mods = $mods
      } elseif (-not $low) {   # v0.95: 매물 줄에 마우스를 올리면 보여 줄 판매자 템 글 (이름·베이스·옵션·방어/DPS)
        $grp = @{}
        foreach ($fld in @('implicitMods', 'enchantMods', 'runeMods', 'explicitMods', 'fracturedMods', 'desecratedMods', 'craftedMods')) {
          $a = @(); foreach ($s in @($x.item.$fld)) { if ($s -and $a.Count -lt 16) { $t = Mod-Text $s; if ($t.Length -gt 200) { $t = $t.Substring(0, 200) }; $a += $t } }
          if ($a.Count) { $grp[$fld] = $a }
        }
        $ex = @{}
        if ($x.item.extended) { foreach ($k in @('pdps', 'edps', 'dps', 'ar', 'ev', 'es')) { $v = $x.item.extended.$k; if ($v) { $ex[$k] = $v } } }
        $one.tip = @{ name = [string]$x.item.name; base = [string]$x.item.typeLine; mods = $grp; ext = $ex }
      }
      $listings += $one
    }
  }
  $msAll = [int]$swAll.ElapsedMilliseconds
  $json = (@{ ok = $true; total = $sr.total; id = [string]$sr.id; at = (Get-Date).ToString('o'); listings = $listings; ms = @{ search = $msS; fetch = $msF; all = $msAll } } | ConvertTo-Json -Depth 8 -Compress)
  if (-not $sessIn) { $trade.cache[$key] = @{ t = Get-Date; json = $json } }
  Write-Host ("  [{0:HH:mm:ss}] 거래소 검색{6}: {1}개 중 {2}개 받음 (검색 {3}ms, 매물 {4}ms, 대기 포함 전체 {5}ms)" -f (Get-Date), $sr.total, $listings.Count, $msS, $msF, $msAll, $(if ($low) { '(비싼 옵션)' } else { '' }))
  return $json
}
# 재화 한글 이름: 카카오 거래소의 항목 목록(data/static)에서 id → 한글 이름만 뽑아 둠.
# 하루에 한 번만 받고(이 PC에 저장), 받지 못하면 대시보드 안의 기본 이름표를 씀.
$curFile = Join-Path $dataDir 'currency_ko.json'
function Trade-Static {
  if ($trade.static -and ((Get-Date) - $trade.static.t).TotalHours -lt 24) { return $trade.static.json }
  if (-not $trade.static -and (Test-Path $curFile)) {
    try {
      $age = ((Get-Date) - (Get-Item $curFile).LastWriteTime).TotalHours
      $j = [IO.File]::ReadAllText($curFile, $utf8)
      $null = $j | ConvertFrom-Json
      $trade.static = @{ t = (Get-Date).AddHours(-$age); json = $j }
      if ($age -lt 24) { return $j }
    } catch {}
  }
  if ((Get-Date) -lt $trade.blockedUntil -or ($trade.staticTry -and ((Get-Date) - $trade.staticTry).TotalMinutes -lt 10)) {
    if ($trade.static) { return $trade.static.json }
    return (Err-Json 'rate')
  }
  $trade.staticTry = Get-Date
  $sess = Load-Session; if (-not $sess) { $sess = @{ cookie = ''; ua = '' } }
  $r = Trade-Call 'GET' ($tradeBase + 'data/static') $null $sess
  $e = Trade-Error $r
  if ($e) { if ($trade.static) { return $trade.static.json }; return (Err-Json $e) }
  $map = [ordered]@{}
  foreach ($g in @(($r.text | ConvertFrom-Json).result)) {
    foreach ($x in @($g.entries)) {
      $id = [string]$x.id; $tx = [string]$x.text
      if ($id -match '^[a-z0-9][a-z0-9\-]{0,60}$' -and $tx.Length -ge 1 -and $tx.Length -le 60 -and $tx -notmatch '[<>\r\n]' -and -not $map.Contains($id)) { $map[$id] = $tx }
    }
  }
  if ($map.Count -lt 5) { if ($trade.static) { return $trade.static.json }; return (Err-Json 'upstream') }
  $json = (@{ ok = $true; names = $map } | ConvertTo-Json -Depth 4 -Compress)
  $trade.static = @{ t = Get-Date; json = $json }
  try { Ensure-DataDir; [IO.File]::WriteAllText($curFile, $json, $utf8) } catch {}
  Write-Host ("  [{0:HH:mm:ss}] 거래소 재화 한글 이름 {1}개 받음" -f (Get-Date), $map.Count)
  return $json
}
# 희귀 템 옵션 검색용 거래소 옵션 글자틀(data/stats): 한글(카카오) + 영어(pathofexile.com, 영어로 복사한 템용). id는 둘이 같음.
# 하루에 한 번만 받아 이 PC에 저장. 응답 = { ok, ko: [[id, 글자틀, 종류]], en: [...] }
$statsFile = Join-Path $dataDir 'trade_stats.json'
function Stats-Rows([string]$text) {
  Add-Type -AssemblyName System.Web.Extensions
  $js = New-Object System.Web.Script.Serialization.JavaScriptSerializer; $js.MaxJsonLength = 50000000
  $o = $js.DeserializeObject($text); $seen = @{}; $rows = New-Object System.Collections.ArrayList
  foreach ($g in @($o['result'])) {
    $gid = [string]$g['id']; if ($gid -in @('pseudo', 'sanctum', 'skill')) { continue }
    foreach ($e in @($g['entries'])) {
      $id = [string]$e['id']; $k = $id.Substring($id.IndexOf('.') + 1); $tx = [string]$e['text']
      if ($tx.Length -lt 1 -or $tx.Length -gt 300) { continue }
      if ($seen.ContainsKey($k)) { $r = $rows[$seen[$k]]; if ($r[2] -notlike ('*' + $gid.Substring(0, 2) + '*')) { $r[2] += $gid.Substring(0, 2) }; continue }
      $seen[$k] = $rows.Add(@($k, $tx, $gid.Substring(0, 2)))
    }
  }
  return ,$rows
}
function Trade-Stats {
  if ($trade.stats -and ((Get-Date) - $trade.stats.t).TotalHours -lt 24) { return $trade.stats.json }
  if (-not $trade.stats -and (Test-Path $statsFile)) {
    try {
      $age = ((Get-Date) - (Get-Item $statsFile).LastWriteTime).TotalHours
      $j = [IO.File]::ReadAllText($statsFile, $utf8)
      if ($j.StartsWith('{"ok":true')) { $trade.stats = @{ t = (Get-Date).AddHours(-$age); json = $j }; if ($age -lt 24) { return $j } }
    } catch {}
  }
  if ((Get-Date) -lt $trade.blockedUntil -or ($trade.statsTry -and ((Get-Date) - $trade.statsTry).TotalMinutes -lt 10)) {
    if ($trade.stats) { return $trade.stats.json }
    return (Err-Json 'rate')
  }
  $trade.statsTry = Get-Date
  $sess = Load-Session; if (-not $sess) { $sess = @{ cookie = ''; ua = '' } }
  $r = Trade-Call 'GET' ($tradeBase + 'data/stats') $null $sess
  $e = Trade-Error $r
  if ($e) { if ($trade.stats) { return $trade.stats.json }; return (Err-Json $e) }
  $ko = Stats-Rows $r.text
  if ($ko.Count -lt 100) { if ($trade.stats) { return $trade.stats.json }; return (Err-Json 'upstream') }
  $en = @()
  try {   # 영어 글자틀은 없어도 됨 (한글 템은 그대로 검색)
    $q = [System.Net.HttpWebRequest]::Create('https://www.pathofexile.com/api/trade2/data/stats')
    $q.Timeout = 15000; $q.UserAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)'; $q.Accept = 'application/json'
    $q.AutomaticDecompression = [System.Net.DecompressionMethods]::GZip -bor [System.Net.DecompressionMethods]::Deflate
    $rs = $q.GetResponse(); try { $sr = New-Object IO.StreamReader($rs.GetResponseStream(), [Text.Encoding]::UTF8); $en = Stats-Rows $sr.ReadToEnd(); $sr.Close() } finally { $rs.Close() }
  } catch { Write-Host ("  영어 옵션 목록을 받지 못했어요: {0}" -f (Mask $_.Exception.Message)) -ForegroundColor Yellow }
  Add-Type -AssemblyName System.Web.Extensions
  $js = New-Object System.Web.Script.Serialization.JavaScriptSerializer; $js.MaxJsonLength = 50000000
  $json = '{"ok":true,"ko":' + $js.Serialize($ko) + ',"en":' + $js.Serialize(@($en)) + '}'
  $trade.stats = @{ t = Get-Date; json = $json }
  try { Ensure-DataDir; [IO.File]::WriteAllText($statsFile, $json, $utf8) } catch {}
  Write-Host ("  [{0:HH:mm:ss}] 거래소 옵션 목록 받음 (한글 {1}개, 영어 {2}개)" -f (Get-Date), $ko.Count, @($en).Count)
  return $json
}
# ---------- 카카오 로그인 창 ----------
# 크롬(없으면 엣지)을 평소 브라우저와 따로 떨어진 전용 프로필(%LOCALAPPDATA%\POE2시세대시보드\login_profile, 내 계정만 열림)로 열고,
# 그 창에서 사용자가 카카오 페이지에 직접 로그인하면, 그 창의 쿠키 중 poe.kakaogames.com 에 보내지는 것만 받아 저장합니다.
# 받자마자 창을 닫고 그 전용 프로필 폴더를 통째로 지웁니다. 평소 쓰는 크롬·엣지 프로필의 쿠키 저장소는 읽지 않습니다.
# 창과의 연결(개발자 연결 포트)은 열 때마다 새 번호를 고르고, 이 PC 안(127.0.0.1)에서만, 로그인 창이 떠 있는 동안만 열립니다.
$profileDir = Join-Path $dataDir 'login_profile'
$oldProfileDir = Join-Path $root 'kakao_login_profile'   # v5까지 쓰던 자리
$tradeHost = 'poe.kakaogames.com'
$testQ = '{"query":{"status":{"option":"online"},"type":"신성한 오브"},"sort":{"price":"asc"}}'
$login = @{ remember = $true; browser = ''; state = 'none'; port = 0; proc = $null; started = [datetime]::MinValue; seenUp = $false; fails = 0; lastFp = ''; lastTest = [datetime]::MinValue; ua = ''; host = ''; league = 'Standard'; ws = '' }

function Find-Browser {
  # 크롬 먼저, 없으면 엣지
  $list = @()
  foreach ($base in @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:LOCALAPPDATA)) { if ($base) { $list += @{ name = 'chrome'; path = "$base\Google\Chrome\Application\chrome.exe" } } }
  $list += @{ name = 'chrome'; reg = 'chrome.exe' }
  foreach ($base in @(${env:ProgramFiles(x86)}, $env:ProgramFiles, $env:LOCALAPPDATA)) { if ($base) { $list += @{ name = 'edge'; path = "$base\Microsoft\Edge\Application\msedge.exe" } } }
  $list += @{ name = 'edge'; reg = 'msedge.exe' }
  foreach ($x in $list) {
    $p = $x.path
    if ($x.reg) {
      $p = $null
      foreach ($hive in @('HKLM', 'HKCU')) {
        try { $v = (Get-ItemProperty ($hive + ':\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\' + $x.reg) -ErrorAction Stop).'(default)'; if ($v) { $p = $v.Trim('"'); break } } catch {}
      }
    }
    if ($p -and (Test-Path $p)) { return @{ name = $x.name; path = $p } }
  }
  return $null
}
function Free-Port {
  $l = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 0); $l.Start()
  $p = $l.LocalEndpoint.Port; $l.Stop(); return $p
}
function Cdp-Get([string]$path) {
  $wc = New-Object System.Net.WebClient; $wc.Proxy = $null; $wc.Encoding = [Text.Encoding]::UTF8
  try { return ($wc.DownloadString("http://127.0.0.1:$($login.port)$path") | ConvertFrom-Json) } finally { $wc.Dispose() }
}
# 브라우저 개발자 연결(DevTools)로 명령 하나 보내고 답 받기
function Cdp-Send([string]$wsUrl, [string]$method) {
  $ws = New-Object System.Net.WebSockets.ClientWebSocket
  $ct = [Threading.CancellationToken]::None
  try {
    if (-not $ws.ConnectAsync([Uri]$wsUrl, $ct).Wait(4000)) { throw 'DevTools 연결 시간 초과' }
    $bytes = [Text.Encoding]::UTF8.GetBytes(('{"id":1,"method":"' + $method + '","params":{}}'))
    if (-not $ws.SendAsync([ArraySegment[byte]]::new($bytes), [System.Net.WebSockets.WebSocketMessageType]::Text, $true, $ct).Wait(4000)) { throw 'DevTools 보내기 시간 초과' }
    $buf = New-Object byte[] 65536
    for ($n = 0; $n -lt 50; $n++) {
      $ms = New-Object IO.MemoryStream
      do {
        $task = $ws.ReceiveAsync([ArraySegment[byte]]::new($buf), $ct)
        if (-not $task.Wait(5000)) { throw 'DevTools 응답 시간 초과' }
        $ms.Write($buf, 0, $task.Result.Count)
        if ($task.Result.MessageType -eq [System.Net.WebSockets.WebSocketMessageType]::Close) { throw 'DevTools 연결이 닫힘' }
      } while (-not $task.Result.EndOfMessage)
      $o = [Text.Encoding]::UTF8.GetString($ms.ToArray()) | ConvertFrom-Json
      if ($o.id -eq 1) { if ($o.error) { throw [string]$o.error.message }; return $o.result }
    }
    throw 'DevTools 응답 없음'
  } finally { try { $ws.Dispose() } catch {} }
}
# poe.kakaogames.com 으로 보내지는 쿠키만 골라 "이름=값; ..." 으로
function Kakao-Cookies($list) {
  $pairs = @()
  foreach ($c in @($list)) {
    if (-not $c) { continue }
    $d = ([string]$c.domain).ToLower()
    $ok = ($d -eq $tradeHost) -or ($d.StartsWith('.') -and ($tradeHost.EndsWith($d) -or ('.' + $tradeHost) -eq $d))
    if (-not $ok) { continue }
    $nm = [string]$c.name; $vl = [string]$c.value
    if ($nm -match $cookieSkip -or $nm -notmatch '^[\w.\-]+$' -or $vl -match '[\r\n;]') { continue }
    $pairs += ($nm + '=' + $vl)
  }
  return ($pairs -join '; ')
}
function Login-Close {
  if ($login.ws) { try { [void](Cdp-Send $login.ws 'Browser.close') } catch {} }
  if ($login.proc) { try { if (-not $login.proc.WaitForExit(3000)) { $login.proc.Kill() } } catch {} }
  $login.proc = $null; $login.ws = ''
}
# 로그인 창 전용 프로필(카카오 로그인 기록이 남는 곳) 지우기. 창이 아직 닫히는 중이면 잠깐 기다렸다 다시
function Remove-Profile {
  $left = $false
  foreach ($d in @($profileDir, $oldProfileDir)) {
    if (-not (Test-Path -LiteralPath $d)) { continue }
    if ((Split-Path $d -Leaf) -notin @('login_profile', 'kakao_login_profile')) { continue }
    $ok = $false
    for ($i = 0; $i -lt 8 -and -not $ok; $i++) {
      try { Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction Stop; $ok = $true } catch { Start-Sleep -Milliseconds 400 }
    }
    if (-not $ok) { $left = $true }
  }
  if ($left) { Write-Host '  로그인 창 기록 폴더를 아직 지우지 못했어요 (창이 열려 있음). 다음에 켤 때 다시 지워요.' -ForegroundColor Yellow }
  return (-not $left)
}
function Login-Json { return (@{ state = $login.state; host = $login.host; browser = $login.browser } | ConvertTo-Json -Compress) }

function Login-Start([string]$league, [bool]$remember) {
  $login.league = $league; $login.remember = $remember
  if ($login.state -in @('opening', 'waiting', 'checking') -and $login.port) {
    try { $null = Cdp-Get '/json/version'; return (Login-Json) } catch {}   # 이미 열려 있으면 그대로
  }
  $b = Find-Browser
  if (-not $b) { $login.state = 'nobrowser'; $login.browser = ''; return (Login-Json) }
  try {
    [void](Remove-Profile)   # 지난번에 남은 기록이 있으면 먼저 지우고 새로 시작
    $login.port = Free-Port; $login.browser = $b.name
    Ensure-DataDir
    New-Item -ItemType Directory -Force -Path $profileDir | Out-Null; [void](Lock-Path $profileDir)
    $dir = Join-Path $profileDir $b.name   # 크롬·엣지는 프로필 형식이 달라 폴더를 나눔
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $a = @("--user-data-dir=`"$dir`"", "--remote-debugging-port=$($login.port)", '--remote-debugging-address=127.0.0.1', '--no-first-run', '--no-default-browser-check',
      '--new-window', '--window-size=560,820', 'https://poe.kakaogames.com/trade2')
    $login.proc = Start-Process -FilePath $b.path -ArgumentList $a -PassThru
    $login.state = 'opening'; $login.started = Get-Date; $login.seenUp = $false; $login.fails = 0
    $login.lastFp = ''; $login.lastTest = [datetime]::MinValue; $login.host = ''; $login.ws = ''
    Write-Host ("  [{0:HH:mm:ss}] 카카오 로그인 창 열기: {1}" -f (Get-Date), $(if ($b.name -eq 'chrome') { '크롬' } else { '엣지' })) -ForegroundColor Green
  } catch {
    $login.state = 'error'
    Write-Host ("  로그인 창을 열지 못했어요: {0}" -f (Mask $_.Exception.Message)) -ForegroundColor Yellow
  }
  return (Login-Json)
}

function Login-Status([bool]$force, [string]$league) {
  if ($league) { $login.league = $league }
  if ($login.state -notin @('opening', 'waiting', 'checking')) { return (Login-Json) }
  $ver = $null; try { $ver = Cdp-Get '/json/version' } catch {}
  if (-not $ver) {
    $login.fails++
    if ($login.seenUp -and $login.fails -ge 3) { $login.state = 'closed'; $login.proc = $null; $login.ws = ''; [void](Remove-Profile) }
    elseif (-not $login.seenUp -and ((Get-Date) - $login.started).TotalSeconds -gt 25) {
      $login.state = 'nodebug'
      Write-Host '  로그인 창과 연결하지 못했어요 (브라우저 개발자 연결이 막혀 있을 수 있어요).' -ForegroundColor Yellow
      Login-Close; [void](Remove-Profile)
    }
    return (Login-Json)
  }
  $login.seenUp = $true; $login.fails = 0; $login.ua = [string]$ver.'User-Agent'; $login.ws = [string]$ver.webSocketDebuggerUrl
  try {
    $all = Cdp-Get '/json/list'
    $pages = @($all | ForEach-Object { $_ } | Where-Object { $_ -and $_.type -eq 'page' })
    $onTrade = @($pages | Where-Object { $_.url -match '^https://poe\.kakaogames\.com/trade2' -and $_.url -notmatch '/login' }).Count -gt 0
    $first = $pages | Select-Object -First 1
    $login.host = $(if ($first -and $first.url -match '^https?://([^/]+)') { $Matches[1] } else { '' })
    $ck = Kakao-Cookies (Cdp-Send $login.ws 'Storage.getCookies').cookies
  } catch {
    Write-Host ("  로그인 창 확인 중 문제: {0}" -f (Mask $_.Exception.Message)) -ForegroundColor Yellow
    $login.state = 'waiting'; return (Login-Json)
  }
  $login.state = 'waiting'
  $due = ((Get-Date) - $login.lastTest).TotalSeconds -ge 4
  if ($ck -and $due -and ($force -or ($onTrade -and $ck -ne $login.lastFp))) {
    # 쿠키가 바뀌고 거래소 화면으로 돌아왔을 때만 검색 1번으로 로그인 확인 (요청 아끼기)
    $login.lastFp = $ck; $login.lastTest = Get-Date
    $j = $null
    try { $j = (Trade-Search $login.league $testQ $false @{ cookie = $ck; ua = $login.ua }) | ConvertFrom-Json } catch {}
    $err = $(if ($j) { [string]$j.error } else { 'network' })
    if ($j -and $j.ok) { $login.state = 'ok' }
    elseif ($err -eq 'rate') { $login.state = 'rate' }
    elseif ($err -eq 'blocked') { $login.state = 'blocked' }
    if ($login.state -in @('ok', 'rate', 'blocked')) {
      $where = Save-Session $ck $login.ua $login.remember; $trade.cache = @{}
      $cnt = @($ck -split '; ').Count
      Write-Host ("  [{0:HH:mm:ss}] 카카오 로그인 연결됨 (쿠키 {1}개, {2}{3})" -f (Get-Date), $cnt, $(if ($where -eq 'file') { "내 계정 전용 폴더에 $sessDays일 저장" } else { '프로그램이 켜진 동안만 기억' }), $(if ($login.state -eq 'blocked') { ', 단 보안 확인 화면에 막힘' } else { '' })) -ForegroundColor Green
      Login-Close
      if (Remove-Profile) { Write-Host '  로그인 창을 닫고 그 창의 기록 폴더를 지웠어요.' -ForegroundColor DarkGray }
    }
  }
  return (Login-Json)
}
function Read-Body($ctx) {
  if ($ctx.Request.ContentLength64 -gt 16384) { return $null }
  $sr = New-Object IO.StreamReader($ctx.Request.InputStream, [Text.Encoding]::UTF8); $t = $sr.ReadToEnd(); $sr.Close()
  try { return ($t | ConvertFrom-Json) } catch { return $null }
}
# 다른 웹사이트(또는 주소를 속이는 공격)가 이 PC의 중계 서버를 몰래 부르지 못하게:
# 주소(Host)·출처(Origin)가 이 창의 localhost 인지, 이번 실행 전용 열쇠(토큰)를 가졌는지 확인
function Host-Ok($ctx) {
  $h = [string]$ctx.Request.Headers['Host']
  return ($h -eq "localhost:$port" -or $h -eq "127.0.0.1:$port")
}
# 주소 값은 UTF-8로 직접 풂. Windows PowerShell 5.1의 QueryString은 한글을 시스템 코드(CP949)로 풀어 깨뜨림(호린이·샤다우 같은 이름)
function Q-Utf8($ctx, [string]$k) {
  $raw = [string]$ctx.Request.RawUrl; $i = $raw.IndexOf('?'); if ($i -lt 0) { return '' }
  foreach ($kv in $raw.Substring($i + 1).Split('&')) {
    $p = $kv.Split([char[]]'=', 2)
    if ($p.Count -eq 2 -and [Uri]::UnescapeDataString($p[0]) -eq $k) { try { return [Uri]::UnescapeDataString($p[1].Replace('+', ' ')) } catch { return '' } }
  }
  return ''
}
function Is-OwnPage($ctx) {
  if (-not (Host-Ok $ctx)) { return $false }
  $o = [string]$ctx.Request.Headers['Origin']
  if ($o -and $o -ne "http://localhost:$port" -and $o -ne "http://127.0.0.1:$port") { return $false }
  $t = [string]$ctx.Request.Headers['X-Poe2-Token']
  if ($t.Length -ne $token.Length) { return $false }
  $d = 0
  for ($i = 0; $i -lt $t.Length; $i++) { $d = $d -bor ([int]$t[$i] -bxor [int]$token[$i]) }
  return ($d -eq 0)
}

# 켤 때 정리: v5까지 프로그램 폴더에 두던 로그인 값은 내 계정 전용 폴더로 옮기고 지움, 남은 로그인 창 기록도 지움
if (Test-Path -LiteralPath $oldSessFile) {
  $moved = $false
  try {
    $o = [IO.File]::ReadAllText($oldSessFile) | ConvertFrom-Json
    $sec = ConvertTo-SecureString ([string]$o.c)
    $bs = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($sec)
    try { $oc = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bs) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bs) }
    if ($oc) { [void](Save-Session $oc ([string]$o.ua) $true); $moved = $true }
    $oc = $null
  } catch {}
  try { Remove-Item -LiteralPath $oldSessFile -Force -ErrorAction Stop } catch {}
  Write-Host ("  예전 로그인 값 파일을 프로그램 폴더에서 지웠어요{0}." -f $(if ($moved) { ' (내 계정 전용 폴더로 옮김)' } else { '' })) -ForegroundColor DarkGray
}
if ((Test-Path -LiteralPath $profileDir) -or (Test-Path -LiteralPath $oldProfileDir)) { [void](Remove-Profile) }
if (Test-Path -LiteralPath $dataDir) { [void](Lock-Path $dataDir) }

# 클립보드 감시: POE2 아이템 글자(Ctrl+C)만 골라서 대시보드에 넘김. 일반 복사는 무시하고 어디에도 저장하지 않음.
$clipSeq = 0; $clipText = ''; $clipErrShown = $false; $pageSeen = $false; $clipAt = [datetime]::MinValue
# Windows가 복사할 때마다 올리는 번호(같은 아이템을 다시 복사해도 감지). 못 쓰면 글자 비교로 대신함.
$winSeq = $null
try {
  Add-Type -Namespace Poe2Dash -Name Clip -MemberDefinition '[DllImport("user32.dll")] public static extern uint GetClipboardSequenceNumber();' -ErrorAction Stop
  $winSeq = { [Poe2Dash.Clip]::GetClipboardSequenceNumber() }
} catch { $winSeq = $null }
$formsOk = $false
try { Add-Type -AssemblyName System.Windows.Forms -ErrorAction Stop; $formsOk = $true } catch {}
function Read-Clip {
  # 게임이 클립보드를 쓰는 중이면 잠겨 있을 수 있어서 몇 번 다시 시도
  $err = ''
  for ($i = 0; $i -lt 4; $i++) {
    try { $t = Get-Clipboard -Raw -ErrorAction Stop; return [string]$t } catch { $err = $_.Exception.Message }
    if ($formsOk) { try { $t = [System.Windows.Forms.Clipboard]::GetText(); return [string]$t } catch { $err = $_.Exception.Message } }
    Start-Sleep -Milliseconds 50
  }
  if (-not $script:clipErrShown) {
    $script:clipErrShown = $true
    Write-Host ("  클립보드를 읽지 못했어요: {0}" -f $err) -ForegroundColor Yellow
  }
  return ''
}
function Norm-Clip([string]$t) {
  # BOM·보이지 않는 글자·특수 공백 정리, 줄바꿈 통일
  $t = $t -replace "[\uFEFF\u200B\u200C\u200D\u2060]", '' -replace "\u00A0", ' ' -replace "\r\n?", "`n"
  return $t.Trim()
}
# 아이템 글자 판별(느슨하게): 구분선(----- 5개 이상) + 3줄 이상, 또는 희귀도/아이템 종류 줄 + 2줄 이상
function Clip-Kind([string]$t) {
  if ($t.Length -lt 10) { return 'other' }
  if ($t.Length -le 500000 -and $t -cmatch '^eN[A-Za-z0-9_\-+/]{200,}={0,2}$') { return 'pob' }   # poe.ninja의 Path of Building 가져오기 코드
  if ($t.Length -gt 20000) { return 'other' }
  $lines = @($t -split "`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ })
  $sep = $t -match '(?m)^\s*-{5,}\s*$'
  $key = $t -match '(희귀도|아이템\s*종류|Rarity|Item\s*Class)\s*[:：]'
  if (($sep -and $lines.Count -ge 3) -or ($key -and $lines.Count -ge 2)) { return 'item' }
  # v0.85 상점·거래소에서 복사한 글자: 구분선·희귀도 줄 없이 이름부터 한 줄씩 옴 → 아이템 레벨/요구 사항/속성 줄로 판별
  if ($lines.Count -ge 3 -and $lines.Count -le 80 -and $t -match '(?m)^\s*(아이템 레벨|Item Level)\s*[:：]\s*\d' -and $t -match '(?m)^\s*(요구 사항|요구사항|Requires|Requirements|퀄리티|물리 피해|방어도|회피|에너지 보호막|Quality|Physical Damage|Armour|Evasion|Energy Shield)\b') { return 'item' }
  if ($sep -or $key) { return 'near' }
  return 'other'
}
$lastClip = Norm-Clip (Read-Clip)   # 켜기 전에 복사돼 있던 내용은 무시
$lastWin = $(if ($winSeq) { & $winSeq } else { 0 })
Write-Host ("  클립보드 감시: {0}" -f $(if ($winSeq) { '켜짐 (복사 번호 방식)' } else { '켜짐 (글자 비교 방식)' })) -ForegroundColor DarkGray

# Ctrl+C 감시 (v0.79): 50ms마다 복사 번호를 보고, 새 아이템이면 기다리던 대시보드 요청(롱 폴링)에 바로 답함.
$clipWait = New-Object System.Collections.ArrayList   # 대시보드가 '새 복사 있으면 바로 알려 줘' 하고 걸어 둔 요청들
$clipTick = 0
$lastNetMs = 0
function Answer-Clip($w) {
  $obj = @{ seq = $script:clipSeq }
  if ($script:clipSeq -gt $w.since) { $obj.text = $script:clipText }
  try { Send $w.ctx 200 'application/json; charset=utf-8' $utf8.GetBytes(($obj | ConvertTo-Json -Compress)) } catch { try { $w.ctx.Response.Abort() } catch {} }
}
function Flush-ClipWait([bool]$all) {
  if ($clipWait.Count -eq 0) { return }
  $now = Get-Date
  foreach ($w in @($clipWait)) {
    if ($all -or $script:clipSeq -gt $w.since -or ($now - $w.t).TotalSeconds -ge 20) { $clipWait.Remove($w); Answer-Clip $w }
  }
}
function Clip-Request($ctx) {
  if (-not $script:pageSeen) { $script:pageSeen = $true; Write-Host ("  [{0:HH:mm:ss}] 대시보드 화면 연결됨 - 이제 게임에서 Ctrl+C 하면 떠요" -f (Get-Date)) -ForegroundColor Green }
  $since = 0; [void][int]::TryParse([string]$ctx.Request.QueryString['since'], [ref]$since)
  $w = @{ ctx = $ctx; since = $since; t = Get-Date }
  if ($ctx.Request.QueryString['wait'] -eq '1' -and $since -ge 0 -and $script:clipSeq -le $since) {
    # 새 복사가 생길 때까지(최대 20초) 답을 미뤘다가, 생기는 즉시 답함
    while ($clipWait.Count -ge 4) { $o = $clipWait[0]; $clipWait.RemoveAt(0); Answer-Clip $o }
    [void]$clipWait.Add($w)
  } else { Answer-Clip $w }
}
function Poll-Clip {
  if (-not $script:clipReady) { return }
  $changed = $false
  if ($winSeq) { $ws = & $winSeq; if ($ws -ne $script:lastWin) { $script:lastWin = $ws; $changed = $true } }
  else { $script:clipTick++; if (($script:clipTick % 6) -ne 0) { Flush-ClipWait $false; return } }   # 번호를 못 쓰면 0.3초마다 글자 비교
  if ($changed -or -not $winSeq) {
    $c = Norm-Clip (Read-Clip)
    if ($changed -or $c -ne $script:lastClip) {
      if ($changed -and -not $c) { Start-Sleep -Milliseconds 40; $c = Norm-Clip (Read-Clip) }   # 게임이 아직 쓰는 중이면 잠깐 뒤 다시
      $script:lastClip = $c
      $kind = Clip-Kind $c
      $ts = '{0:HH:mm:ss}' -f (Get-Date)
      if ($kind -eq 'item' -and $c -eq $script:clipText -and ((Get-Date) - $script:clipAt).TotalMilliseconds -lt 1500) {
        # 게임이 한 번 복사할 때 번호가 여러 번 오르는 경우: 같은 글자를 두 번 보내지 않음
      } elseif ($kind -eq 'item') {
        $script:clipSeq++; $script:clipText = $c; $script:clipAt = Get-Date; $script:lastActive = Get-Date
        Flush-ClipWait $false   # 화면에 먼저 넘기고 나서 기록
        $first = ($c -split "`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ -and $_ -notmatch '^((아이템\s*)?(종류|희귀도)|Item Class|Rarity)\s*[:：]' } | Select-Object -First 1)
        Write-Host ("  [{0}] 아이템 복사 감지: {1}{2}" -f $ts, $first, $(if ($script:pageSeen) { '' } else { '  (대시보드 화면이 아직 연결 안 됨)' })) -ForegroundColor Cyan
      } elseif ($kind -eq 'pob') {
        $script:clipSeq++; $script:clipText = $c; $script:clipAt = Get-Date; $script:lastActive = Get-Date
        Flush-ClipWait $false
        Write-Host ("  [{0}] Path of Building 코드 복사 감지 ({1}글자)" -f $ts, $c.Length) -ForegroundColor Cyan
      } elseif ($kind -eq 'near') {
        $n = @($c -split "`n" | Where-Object { $_.Trim() }).Count
        $f1 = Mask ((($c -split "`n")[0]).Trim()); if ($f1.Length -gt 40) { $f1 = $f1.Substring(0, 40) + '…' }
        Write-Host ("  [{0}] 아이템 글자 같지만 판별 못 함 ({1}줄, 첫 줄: {2})" -f $ts, $n, $f1) -ForegroundColor Yellow
      } elseif ($c) {
        # 내용은 찍지 않음 (비밀번호·쿠키를 복사했을 수도 있어서)
        Write-Host ("  [{0}] 일반 복사 감지 ({1}글자, {2}줄) - 아이템 글자가 아니라 무시" -f $ts, $c.Length, @($c -split "`n").Count) -ForegroundColor DarkGray
      } else {
        Write-Host ("  [{0}] 복사 감지, 글자 없음 (그림 등) - 무시" -f $ts) -ForegroundColor DarkGray
      }
    }
  }
  Flush-ClipWait $false
}
$clipReady = $true

# v0.82: 대시보드가 열려 있고 카카오 로그인이 살아 있으면, 45초 넘게 거래소를 안 쓴 동안 카카오 첫 화면 주소에
# 머리말만 묻는 가벼운 요청(HEAD)을 보내 연결을 데워 둠. 거래소 API가 아니라 요청 한도와 상관없고, 로그인 값도 안 보냄.
$kakaoOk = $false
$warm = @{ last = [datetime]::MinValue; task = $null }
function Warm-Kakao {
  if ($warm.task) {
    if (-not $warm.task.IsCompleted) { return }
    try { if ($warm.task.IsFaulted) { $er = $warm.task.Exception.InnerException; if ($er -and $er.Response) { $er.Response.Close() } } else { $warm.task.Result.Close() } } catch {}
    $warm.task = $null
  }
  if (-not $script:kakaoOk -or -not $script:pageSeen) { return }
  $now = Get-Date
  if (($now - $script:lastActive).TotalMinutes -gt 10) { return }
  $lastUse = $warm.last
  if ($trade.lastSearch -gt $lastUse) { $lastUse = $trade.lastSearch }
  if ($trade.lastFetch -gt $lastUse) { $lastUse = $trade.lastFetch }
  if (($now - $lastUse).TotalSeconds -lt 45) { return }
  $warm.last = $now
  try {
    $wr = [System.Net.HttpWebRequest]::Create('https://poe.kakaogames.com/favicon.ico')
    $wr.Method = 'HEAD'; $wr.Timeout = 10000; $wr.KeepAlive = $true; $wr.AllowAutoRedirect = $false
    $wr.UserAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)'
    if ($noProxy) { $wr.Proxy = $null }
    try { $wr.ServicePoint.SetTcpKeepAlive($true, 30000, 5000) } catch {}
    $warm.task = $wr.GetResponseAsync()
  } catch { $warm.task = $null }
}

$quitNow = $false; $lastActive = Get-Date
$idleHours = 2   # 창 없이 켜졌을 때, 대시보드 화면도 Ctrl+C 도 2시간 동안 없으면 저절로 꺼짐 (브라우저를 닫고 잊었을 때 대비)
try {
  :main while ($listener.IsListening) {
    if ($deferred.Count -gt 0) { $ctx = $deferred[0]; $deferred.RemoveAt(0) }   # 거래소를 기다리는 동안 줄 세워 둔 요청 먼저
    else {
    if (-not $pending) { $pending = $listener.GetContextAsync() }
    while (-not $pending.AsyncWaitHandle.WaitOne(50)) {
      if ($Hidden -and ((Get-Date) - $lastActive).TotalHours -ge $idleHours -and $login.state -notin @('opening', 'waiting', 'checking')) {
        Write-Host ("  [{0:HH:mm:ss}] {1}시간 동안 대시보드 화면 연결이 없어 저절로 꺼요." -f (Get-Date), $idleHours)
        break main
      }
      if ($login.state -in @('opening', 'waiting', 'checking') -and ((Get-Date) - $login.started).TotalMinutes -gt 15) {
        # 로그인 창을 15분 넘게 그대로 두면 닫고 기록도 지움 (개발자 연결 포트가 계속 열려 있지 않게)
        Login-Close; $login.state = 'timeout'; [void](Remove-Profile)
        Write-Host '  로그인 창을 15분 동안 끝내지 않아 닫았어요.' -ForegroundColor Yellow
      }
      Poll-Clip
      Warm-Kakao
    }
    $ctx = $pending.Result; $pending = $listener.GetContextAsync()   # 다음 요청을 미리 받아 둠 → 거래소를 기다리는 동안 Side-Requests가 취소를 볼 수 있음
    }
    try {
      $path = $ctx.Request.Url.AbsolutePath
      if (-not (Host-Ok $ctx)) { Send $ctx 403 'text/plain' $utf8.GetBytes('forbidden'); continue }
      if ($path.StartsWith('/api/') -and -not (Is-OwnPage $ctx)) { Send $ctx 403 'application/json; charset=utf-8' $utf8.GetBytes('{"ok":false,"error":"token"}'); continue }
      if ($path.StartsWith('/api/')) { $lastActive = Get-Date }
      if ($path -eq '/' -or $path -eq '/index.html' -or $path -eq '/poe2-price.html') {
        Send $ctx 200 'text/html; charset=utf-8' (Page-Bytes)
      }
      elseif ($path -eq '/api/quit' -and $ctx.Request.HttpMethod -eq 'POST') {
        Send $ctx 200 'application/json; charset=utf-8' $utf8.GetBytes('{"ok":true}')
        Write-Host ("  [{0:HH:mm:ss}] 대시보드에서 [끄기]를 눌러 프로그램을 꺼요." -f (Get-Date)) -ForegroundColor Green
        $quitNow = $true
      }
      elseif ($path -eq '/api/clip') { Clip-Request $ctx }
      elseif ($path -eq '/api/trade/cancel' -and $ctx.Request.HttpMethod -eq 'POST') {
        Cancel-Upto $ctx; Send $ctx 200 'application/json; charset=utf-8' $utf8.GetBytes('{"ok":true}')   # 검색 중이 아닐 때 온 취소: 번호만 기억 (아직 처리 안 한 그 번호 이하 검색이 오면 바로 버림)
      }
      elseif ($path.StartsWith('/api/trade/')) {
        $J = 'application/json; charset=utf-8'
        $m = $ctx.Request.HttpMethod
        if ($path -eq '/api/trade/session' -and $m -eq 'GET') {
          Send $ctx 200 $J $utf8.GetBytes(((Session-Info) | ConvertTo-Json -Compress))
        }
        elseif ($path -eq '/api/trade/session' -and $m -eq 'POST') {
          $b = Read-Body $ctx
          $c = $(if ($b -and $b.cookie) { Clean-Cookie ([string]$b.cookie) } else { '' })
          if (-not $c -or $c.Length -gt 8000) { Send $ctx 400 $J $utf8.GetBytes('{"ok":false,"error":"badcookie"}'); continue }
          $ua = [string]$b.ua; if ($ua.Length -gt 400 -or $ua -match '[\r\n]') { $ua = '' }
          $rem = $true; if ($b.remember -eq $false) { $rem = $false }
          $where = Save-Session $c $ua $rem; $trade.cache = @{}
          $cnt = @($c -split '; ').Count
          Write-Host ("  [{0:HH:mm:ss}] 카카오 거래소 로그인 값 받음 (쿠키 {1}개, {2})" -f (Get-Date), $cnt, $(if ($where -eq 'file') { "내 계정 전용 폴더에 $sessDays일 저장" } else { '프로그램이 켜진 동안만 기억' })) -ForegroundColor Green
          Send $ctx 200 $J $utf8.GetBytes((@{ ok = $true; set = $true; remember = ($where -eq 'file') } | ConvertTo-Json -Compress))
        }
        elseif ($path -eq '/api/trade/session' -and $m -eq 'DELETE') {
          $memSess = $null; Remove-SessionFiles
          $trade.cache = @{}; $knownSecrets = @()
          Login-Close; $login.state = 'none'
          $kept = -not (Remove-Profile)
          Write-Host ("  [{0:HH:mm:ss}] 카카오 로그인 값 지움" -f (Get-Date))
          Send $ctx 200 $J $utf8.GetBytes((@{ ok = $true; set = $false; profileKept = $kept } | ConvertTo-Json -Compress))
        }
        elseif ($path -eq '/api/trade/login/start' -and $m -eq 'POST') {
          $b = Read-Body $ctx
          $lg = $(if ($b -and [string]$b.league -match '^[\w \-]{1,60}$') { [string]$b.league } else { 'Standard' })
          $rem = $true; if ($b -and $b.remember -eq $false) { $rem = $false }
          Send $ctx 200 $J $utf8.GetBytes((Login-Start $lg $rem))
        }
        elseif ($path -eq '/api/trade/login/status' -and $m -eq 'GET') {
          $lg = [string]$ctx.Request.QueryString['league']; if ($lg -notmatch '^[\w \-]{1,60}$') { $lg = '' }
          $out = $null
          try { $out = Login-Status ($ctx.Request.QueryString['force'] -eq '1') $lg } catch { $login.state = 'error'; $out = Login-Json; Write-Host ("  로그인 확인 오류: {0}" -f (Mask $_.Exception.Message)) -ForegroundColor Yellow }
          Send $ctx 200 $J $utf8.GetBytes($out)
        }
        elseif ($path -eq '/api/trade/static' -and $m -eq 'GET') {
          $out = $null
          try { $out = Trade-Static } catch { $out = Err-Json 'network' $_.Exception.Message }
          Send $ctx 200 $J $utf8.GetBytes($out)
        }
        elseif ($path -eq '/api/trade/stats' -and $m -eq 'GET') {
          $out = $null
          try { $out = Trade-Stats } catch { $out = Err-Json 'network' $_.Exception.Message }
          Send $ctx 200 $J $utf8.GetBytes($out)
        }
        elseif ($path -eq '/api/trade/search' -and $m -eq 'POST') {
          $b = Read-Body $ctx
          $league = [string]$b.league; $q = [string]$b.q
          if ($league -notmatch '^[\w \-]{1,60}$' -or $q.Length -lt 2 -or $q.Length -gt 6000 -or -not $q.StartsWith('{')) { Send $ctx 400 $J $utf8.GetBytes('{"ok":false,"error":"bad"}'); continue }
          try { $null = $q | ConvertFrom-Json } catch { Send $ctx 400 $J $utf8.GetBytes('{"ok":false,"error":"bad"}'); continue }
          $out = $null
          $rid = 0; [void][long]::TryParse([string]$b.rid, [ref]$rid); $script:curRid = $rid
          try { $out = Trade-Search $league $q (-not [bool]$b.countOnly) $null ([bool]$b.mods -or [bool]$b.low) ([bool]$b.low -and -not [bool]$b.mods) } catch { $out = Err-Json 'network' $_.Exception.Message }
          Send $ctx 200 $J $utf8.GetBytes($out)
        }
        else { Send $ctx 404 $J $utf8.GetBytes('{"error":"not found"}') }
      }
      elseif ($path -eq '/api/store' -and $ctx.Request.HttpMethod -eq 'POST') {
        # v0.86 저장 자료 한 칸 저장/지우기: { key: 'poe2price.…', value: 글자 또는 null }
        $ok = $false
        if ($ctx.Request.ContentLength64 -le 4194304) {
          $sr = New-Object IO.StreamReader($ctx.Request.InputStream, [Text.Encoding]::UTF8); $bt = $sr.ReadToEnd(); $sr.Close()
          $b = $null; try { $b = $bt | ConvertFrom-Json } catch {}
          if ($b -and ([string]$b.key) -cmatch $storeKeyRe) {
            $k = [string]$b.key
            if ($null -eq $b.value) { $store.Remove($k) } elseif ($b.value -is [string]) { $store[$k] = [string]$b.value }
            try { Save-Store; $ok = $true } catch { Write-Host ("  저장 자료를 파일에 쓰지 못했어요: {0}" -f $_.Exception.Message) -ForegroundColor Yellow }
          }
        }
        Send $ctx 200 'application/json; charset=utf-8' $utf8.GetBytes($(if ($ok) { '{"ok":true}' } else { '{"ok":false}' }))
      }
      elseif ($path -eq '/api/update/check' -and $ctx.Request.HttpMethod -eq 'GET') {
        $out = $null
        try { $out = Upd-Check } catch { $out = Err-Json 'network' $_.Exception.Message }
        Send $ctx 200 'application/json; charset=utf-8' $utf8.GetBytes($out)
      }
      elseif ($path -eq '/api/update/apply' -and $ctx.Request.HttpMethod -eq 'POST') {
        $out = $null; $restart = $false
        try { $out = Upd-Apply; $restart = $out -match '"ok":true' } catch { Write-Host ("  업데이트 실패: {0}" -f (Mask $_.Exception.Message)) -ForegroundColor Yellow; $out = Err-Json 'failed' $_.Exception.Message }
        Send $ctx 200 'application/json; charset=utf-8' $utf8.GetBytes($out)
        if ($restart) { try { Upd-Restart } catch {}; $quitNow = $true }
      }
      elseif ($path -eq '/api/build/ninja' -and $ctx.Request.HttpMethod -eq 'GET') {
        $kind = Q-Utf8 $ctx 'kind'; $lg = Q-Utf8 $ctx 'league'; $ac = Q-Utf8 $ctx 'account'; $nm = Q-Utf8 $ctx 'name'
        $okName = '^[^/\\?#&%\s<>"'']{1,64}$'
        if ($kind -notmatch '^(builds|profile)$' -or $lg -notmatch '^[a-z0-9-]{1,60}$' -or $ac -notmatch $okName -or $nm -notmatch $okName) { Send $ctx 400 'application/json; charset=utf-8' $utf8.GetBytes('{"ok":false,"error":"bad"}'); continue }
        $out = $null
        try { $out = Ninja-Character $kind $lg $ac $nm } catch { Write-Host ("  [{0:HH:mm:ss}] 빌드 장비 실패: {1}" -f (Get-Date), (Mask $_.Exception.Message)) -ForegroundColor Yellow; $out = $utf8.GetBytes((Err-Json 'network' $_.Exception.Message)) }
        Send $ctx 200 'application/json; charset=utf-8' $out
      }
      elseif ($path.StartsWith('/api/ninja/')) {
        $sub = $path.Substring(11)
        if ($sub -notmatch $allowed) { Send $ctx 404 'application/json' $utf8.GetBytes('{"error":"not allowed"}'); continue }
        $q = @()
        foreach ($k in @('league', 'type')) {
          $v = $ctx.Request.QueryString[$k]
          if ($v) { $q += ($k + '=' + [Uri]::EscapeDataString($v)) }
        }
        $target = $upstream + $sub + $(if ($q.Count) { '?' + ($q -join '&') } else { '' })
        $hit = $cache[$target]
        if ($hit -and ((Get-Date) - $hit.t).TotalSeconds -lt $cacheSec) {
          Send $ctx 200 'application/json; charset=utf-8' $hit.b
        } else {
          try {
            $wc = New-Object System.Net.WebClient
            $wc.Headers.Add('User-Agent', 'poe2-price-dashboard/1.0 (personal local tool)')
            $wc.Headers.Add('Accept', 'application/json')
            $bytes = $wc.DownloadData($target)
            $cache[$target] = @{ t = Get-Date; b = $bytes }
            Send $ctx 200 'application/json; charset=utf-8' $bytes
            Write-Host ("  [{0:HH:mm:ss}] 받음 {1}" -f (Get-Date), $sub + ' ' + $ctx.Request.QueryString['type'])
          } catch {
            Write-Host ("  [{0:HH:mm:ss}] 실패 {1}: {2}" -f (Get-Date), $sub, (Mask $_.Exception.Message)) -ForegroundColor Yellow
            Send $ctx 502 'application/json' $utf8.GetBytes('{"error":"upstream"}')
          } finally { if ($wc) { $wc.Dispose() } }
        }
      }
      else { Send $ctx 404 'text/plain' $utf8.GetBytes('not found') }
    } catch {
      try { $ctx.Response.Abort() } catch {}
    }
    if ($quitNow) { break main }
  }
} finally {
  try { Flush-ClipWait $true } catch {}
  try { Login-Close; [void](Remove-Profile) } catch {}
  $memSess = $null
  try { $listener.Stop(); $listener.Close() } catch {}
  try { $r = [IO.File]::ReadAllText($runFile) | ConvertFrom-Json; if ([int]$r.pid -eq $PID) { Remove-Item -LiteralPath $runFile -Force } } catch {}
  try { Stop-Transcript | Out-Null } catch {}
}
