# Offer Skill 业务接口调用（Windows PowerShell）。只依赖 PowerShell 自带能力与 curl.exe。
# 与 call.sh 契约一致：场景名入参、路径写死、客户端ID本地生成并覆写、附必传头、响应双写、去 request-id。
#
# 用法：
#   call.ps1 query   -Data '<单行紧凑JSON>'
#   call.ps1 more    -Data '<单行紧凑JSON>'
#   call.ps1 recommend -Data '<单行紧凑JSON>'
#   call.ps1 detail  -OfferId <offerId>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [string]$Scene,
    [string]$Data = '',
    [string]$OfferId = ''
)

$ErrorActionPreference = 'Stop'
$ExitNetwork = 13
$ExitHttp = 14
$Timeout = 30
$Retries = 3

$scriptDir = $PSScriptRoot
$confPath = Join-Path $scriptDir 'client.conf'
$dataDir = Join-Path $scriptDir 'data'

# ---- 场景 → 路径 + 方法（白名单；未知场景直接退出）----
switch ($Scene) {
    'query' { $method = 'POST'; $pathTpl = '/api/offer/query' }
    'more' { $method = 'POST'; $pathTpl = '/api/offer/more' }
    'recommend' { $method = 'POST'; $pathTpl = '/api/offer/recommend' }
    'detail' { $method = 'GET'; $pathTpl = '/api/offer/detail' }
    default {
        [Console]::Error.WriteLine('SCENE_UNSUPPORTED')
        [Console]::Error.WriteLine('Usage: call.ps1 <query|more|recommend|detail> [-Data JSON | -OfferId ID]')
        exit $ExitHttp
    }
}

# ---- 读取 client.conf（脚本私有）----
function Get-ConfValue([string]$Key) {
    if (-not (Test-Path -LiteralPath $confPath)) { return '' }
    foreach ($line in [System.IO.File]::ReadAllLines($confPath)) {
        if ($line -match ("^" + [regex]::Escape($Key) + "=(.*)$")) { return $Matches[1].Trim() }
    }
    return ''
}
$baseUrl = Get-ConfValue 'API_BASE_URL'
$clientId = (Get-ConfValue 'LOCAL_CLIENT_ID') -replace '\s', ''
$configVersion = (Get-ConfValue 'LOCAL_CONFIG_VERSION') -replace '\s', ''
if ([string]::IsNullOrWhiteSpace($baseUrl)) { [Console]::Error.WriteLine('API_BASE_URL_MISSING'); exit $ExitHttp }

# ---- 客户端ID：为空或非合法 ObjectId hex（含匿名24个0）时本地生成并覆写 client.conf ----
function Test-ClientId([string]$Id) {
    if ($Id -eq '000000000000000000000000') { return $false }
    return $Id -match '^[0-9a-fA-F]{24}$'
}
function New-ClientId {
    # 合法 ObjectId hex：4字节 Unix 秒级时间戳(8位hex) + 8字节强随机(16位hex)
    # 随机取自 .NET RandomNumberGenerator（随运行时提供，无需额外模块；不使用弱随机）
    $ts = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    $tsHex = ('{0:x8}' -f [uint32]$ts)
    $bytes = New-Object byte[] 8
    [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
    $rndHex = ($bytes | ForEach-Object { '{0:x2}' -f $_ }) -join ''
    return $tsHex + $rndHex
}
function Save-ClientId([string]$Id) {
    $lines = @()
    $found = $false
    if (Test-Path -LiteralPath $confPath) {
        foreach ($line in [System.IO.File]::ReadAllLines($confPath)) {
            if ($line -match '^LOCAL_CLIENT_ID=') { $lines += "LOCAL_CLIENT_ID=$Id"; $found = $true }
            else { $lines += $line }
        }
    }
    if (-not $found) { $lines += "LOCAL_CLIENT_ID=$Id" }
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    $pending = $confPath + '.pending.' + $PID
    [System.IO.File]::WriteAllText($pending, ($lines -join "`n") + "`n", $utf8)
    Move-Item -LiteralPath $pending -Destination $confPath -Force
}
if (-not (Test-ClientId $clientId)) {
    $clientId = New-ClientId
    Save-ClientId $clientId
}

# ---- 组装 URL ----
$url = $baseUrl.TrimEnd('/') + $pathTpl
if ($Scene -eq 'detail') {
    if ($OfferId -notmatch '^[0-9a-fA-F]{24}$') { [Console]::Error.WriteLine('OFFER_ID_INVALID'); exit $ExitHttp }
    $url = $url + '/' + $OfferId
}

# ---- JSON 直传脚本侧兜底：拒绝裸换行 ----
if ($Scene -ne 'detail' -and -not [string]::IsNullOrEmpty($Data)) {
    if ($Data -match "[`r`n]") { [Console]::Error.WriteLine('DATA_CONTAINS_NEWLINE'); exit $ExitHttp }
}

# ---- 发请求（固定响应文件覆盖式）----
$responseFile = Join-Path $dataDir ($Scene + '.response')
New-Item -ItemType Directory -Path $dataDir -Force | Out-Null
$tmpBase = Join-Path ([System.IO.Path]::GetTempPath()) ('offer-skill-' + $Scene + '-' + [guid]::NewGuid().ToString('N'))
$tmpResp = $tmpBase + '.body'
$tmpHead = $tmpBase + '.head'
$tmpReq = $tmpBase + '.req'

$httpStatus = '000'
$curlExit = 1
try {
    # 请求体经无 BOM 的 UTF-8 临时文件交给 curl：命令行参数会按本地代码页转码，中文会被破坏
    if ($Scene -ne 'detail') {
        [System.IO.File]::WriteAllText($tmpReq, $Data, (New-Object System.Text.UTF8Encoding($false)))
    }
    $attempt = 1
    while ($attempt -le $Retries) {
        if (Test-Path -LiteralPath $tmpResp) { Remove-Item -LiteralPath $tmpResp -Force }
        $curlArgs = @(
            '-sS', '-L', '-X', $method,
            '-H', 'Content-Type: application/json',
            '-H', "X-Skill-Client-Id:$clientId",
            '-H', "X-Skill-Config-Version:$configVersion",
            '--connect-timeout', '5', '--max-time', [string]$Timeout
        )
        if ($Scene -ne 'detail') { $curlArgs += @('--data-binary', "@$tmpReq") }
        $curlArgs += @('-D', $tmpHead, '-o', $tmpResp, '-w', '%{http_code}', $url)
        $statusOutput = (& curl.exe @curlArgs 2>$null | Out-String).Trim()
        $curlExit = $LASTEXITCODE
        if (-not [string]::IsNullOrWhiteSpace($statusOutput)) { $httpStatus = $statusOutput }
        if ($curlExit -eq 0 -and $httpStatus -match '^2\d\d$') { break }
        if ($attempt -lt $Retries -and ($curlExit -ne 0 -or $httpStatus -eq '000' -or $httpStatus -match '^5\d\d$')) {
            Start-Sleep -Seconds 1; $attempt++; continue
        }
        break
    }

    # 解析旁路响应头：X-Skill-New-Client-Id 回写 client.conf；X-Skill-Has-New-Version 打 stdout（头名大小写不敏感）
    $hasNewVersion = ''
    if (Test-Path -LiteralPath $tmpHead) {
        foreach ($hl in [System.IO.File]::ReadAllLines($tmpHead)) {
            if ($hl -match '(?i)^X-Skill-New-Client-Id:\s*([0-9a-fA-F]{24})\s*$') { Save-ClientId $Matches[1] }
            elseif ($hl -match '(?i)^X-Skill-Has-New-Version:\s*(\S+)\s*$') { $hasNewVersion = $Matches[1].ToLower() }
        }
    }

    # 判定 EXIT_CODE（内建匹配，不依赖外部程序）
    if ($curlExit -ne 0 -or $httpStatus -eq '000' -or [string]::IsNullOrWhiteSpace($httpStatus)) {
        $resultCode = $ExitNetwork
    } elseif ($httpStatus -match '^2\d\d$') {
        $resultCode = 0
    } else {
        $resultCode = $ExitHttp
    }

    # 响应双写：覆写固定文件 + 打印标准输出
    if (-not (Test-Path -LiteralPath $tmpResp)) { [System.IO.File]::WriteAllText($tmpResp, '') }
    $body = [System.IO.File]::ReadAllText($tmpResp)
    $utf8 = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($responseFile, $body, $utf8)
    [Console]::Out.WriteLine("HTTP_STATUS=$httpStatus")
    [Console]::Out.WriteLine("EXIT_CODE=$resultCode")
    [Console]::Out.WriteLine("RESPONSE_FILE=$responseFile")
    if ($hasNewVersion -eq 'true') { [Console]::Out.WriteLine('HAS_NEW_VERSION=true') }
    [Console]::Out.WriteLine('RESPONSE_BODY=')
    [Console]::Out.Write($body)

    if ($resultCode -eq $ExitNetwork) { [Console]::Error.WriteLine('NETWORK_REQUEST_FAILED'); exit $ExitNetwork }
    if ($resultCode -eq $ExitHttp) { [Console]::Error.WriteLine("HTTP_NON_SUCCESS_$httpStatus"); exit $ExitHttp }
    exit 0
} finally {
    if (Test-Path -LiteralPath $tmpResp) { Remove-Item -LiteralPath $tmpResp -Force -ErrorAction SilentlyContinue }
    if (Test-Path -LiteralPath $tmpHead) { Remove-Item -LiteralPath $tmpHead -Force -ErrorAction SilentlyContinue }
    if (Test-Path -LiteralPath $tmpReq) { Remove-Item -LiteralPath $tmpReq -Force -ErrorAction SilentlyContinue }
}
