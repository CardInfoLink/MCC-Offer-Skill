# Offer Skill config sync (Windows PowerShell) -- user-triggered ("sync/update" scene), NOT run at session start.
# Only depends on PowerShell built-ins and curl.exe.
# NOTE: keep this file ASCII-only (Windows PowerShell 5.1 reads BOM-less UTF-8 as ANSI).
# Chinese literals (placeholder, dict section titles) are built via [char] to avoid non-ASCII bytes in the script.
#
# Flow: read client.conf LOCAL_CLIENT_ID + LOCAL_CONFIG_VERSION -> POST /api/offer/config (7-segment text protocol)
#   -> same version: no update; different version: rebuild dict.txt (# titled 3 sections) and update LOCAL_CONFIG_VERSION.
#
# Stdout:
#   SYNC_STATUS=CHANGED | UNCHANGED | FAILED
#   SYNC_REASON=...        only when FAILED (NETWORK / INVALID_RESPONSE / INTERFACE_ERROR)
#   CONFIG_VERSION=...
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$ExitNetwork = 13
$ExitInterface = 14
$Timeout = 10
$Separator = '=.==.='

# Chinese literals built from code points (keep file ASCII)
$Placeholder = [char]0x65E0                                   # 无
$TitleTag = '# ' + [char]0x6807 + [char]0x7B7E               # # 标签
$TitleBank = '# ' + [char]0x94F6 + [char]0x884C              # # 银行
$TitleRegion = '# ' + [char]0x5730 + [char]0x533A            # # 地区
$NameTag = [char]0x6807 + [char]0x7B7E
$NameBank = [char]0x94F6 + [char]0x884C
$NameRegion = [char]0x5730 + [char]0x533A

$scriptDir = $PSScriptRoot
if ([string]::IsNullOrEmpty($scriptDir)) { $scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path }
$confPath = Join-Path $scriptDir 'client.conf'
$dictPath = Join-Path $scriptDir 'dict.txt'
$utf8 = New-Object System.Text.UTF8Encoding($false)

function Get-ConfValue([string]$Key) {
    if (-not (Test-Path -LiteralPath $confPath)) { return '' }
    foreach ($line in [System.IO.File]::ReadAllLines($confPath)) {
        if ($line -match ("^" + [regex]::Escape($Key) + "=(.*)$")) { return $Matches[1].Trim() }
    }
    return ''
}
$baseUrl = Get-ConfValue 'API_BASE_URL'
$localClientId = (Get-ConfValue 'LOCAL_CLIENT_ID') -replace '\s', ''
$localVersion = (Get-ConfValue 'LOCAL_CONFIG_VERSION') -replace '\s', ''

function Sync-Fail([string]$Reason, [int]$Code) {
    [Console]::Out.WriteLine('SYNC_STATUS=FAILED')
    [Console]::Out.WriteLine("SYNC_REASON=$Reason")
    [Console]::Out.WriteLine("CONFIG_VERSION=$localVersion")
    exit $Code
}
if ([string]::IsNullOrWhiteSpace($baseUrl)) { Sync-Fail 'NO_ENDPOINT' $ExitNetwork }

# segment: split response by separator, take Nth (1-based), trim CR and blank edges
function Get-Segment([string]$Resp, [int]$N) {
    $parts = $Resp -split [regex]::Escape($Separator)
    if ($N -lt 1 -or $N -gt $parts.Count) { return '' }
    return ($parts[$N - 1] -replace "`r", '').Trim("`n")
}
# current section body from existing dict.txt (lines under "# <name>" until next "# ")
function Get-DictSection([string]$Name) {
    if (-not (Test-Path -LiteralPath $dictPath)) { return '' }
    $lines = [System.IO.File]::ReadAllLines($dictPath)
    $out = New-Object System.Collections.Generic.List[string]
    $in = $false
    foreach ($l in $lines) {
        if ($l -match '^# (.+)$') { $in = ($Matches[1] -eq $Name); continue }
        if ($in) { $out.Add($l) }
    }
    return ($out -join "`n").Trim("`n")
}

$configUrl = $baseUrl.TrimEnd('/') + '/api/offer/config'
# 请求体脚本内手拼后写入无 BOM 临时文件，用 --data-binary @file 精确传给 curl.exe。
# 不直传字符串：PowerShell 向 curl.exe 直传含 {}" 的字符串时字节不稳，config 接口严格 JSON 绑定会判格式错；
# 临时文件是脚本内部实现（脚本本身仍零命令行入参），放 scripts/data 下避免系统临时目录路径传 @file 的兼容问题。
$reqJson = '{"clientId":"' + $localClientId + '","configVersion":"' + $localVersion + '"}'

$dataDir = Join-Path $scriptDir 'data'
New-Item -ItemType Directory -Path $dataDir -Force | Out-Null
$tmp = Join-Path $dataDir ('.sync-' + [guid]::NewGuid().ToString('N'))
$reqFile = $tmp + '.req'
try {
    [System.IO.File]::WriteAllText($reqFile, $reqJson, $utf8)  # $utf8 = 无 BOM
    $curlArgs = @('-sS', '-L', '-X', 'POST', '-H', 'Content-Type: application/json',
        '--connect-timeout', '5', '--max-time', [string]$Timeout, '--data-binary', "@$reqFile",
        '-o', $tmp, '-w', '%{http_code}', $configUrl)
    $null = (& curl.exe @curlArgs 2>$null | Out-String)
    $curlExit = $LASTEXITCODE
    if ($curlExit -ne 0 -or -not (Test-Path -LiteralPath $tmp)) { Sync-Fail 'NETWORK' $ExitNetwork }
    $response = [System.IO.File]::ReadAllText($tmp, $utf8)
    if ([string]::IsNullOrWhiteSpace($response)) { Sync-Fail 'NETWORK' $ExitNetwork }

    $parts = $response -split [regex]::Escape($Separator)
    if ($parts.Count -ne 7) { Sync-Fail 'INVALID_RESPONSE' $ExitInterface }
    if ((Get-Segment $response 1) -ne 'S000000') { Sync-Fail 'INTERFACE_ERROR' $ExitInterface }

    $regions = Get-Segment $response 3
    $banks = Get-Segment $response 4
    $tags = Get-Segment $response 5
    $responseClientId = Get-Segment $response 6
    $responseVersion = Get-Segment $response 7

    # sync-issued clientId (seg6): write back only when local is empty, to avoid call.* generating a different one (double id)
    if (-not [string]::IsNullOrEmpty($responseClientId) -and $responseClientId -ne $Placeholder -and [string]::IsNullOrEmpty($localClientId) -and $responseClientId -match '^[0-9a-fA-F]{24}$') {
        $cidLines = @(); $cidFound = $false
        foreach ($line in [System.IO.File]::ReadAllLines($confPath)) {
            if ($line -match '^LOCAL_CLIENT_ID=') { $cidLines += "LOCAL_CLIENT_ID=$responseClientId"; $cidFound = $true }
            else { $cidLines += $line }
        }
        if (-not $cidFound) { $cidLines += "LOCAL_CLIENT_ID=$responseClientId" }
        $cidPending = $confPath + '.cid.' + $PID
        [System.IO.File]::WriteAllText($cidPending, ($cidLines -join "`n") + "`n", $utf8)
        Move-Item -LiteralPath $cidPending -Destination $confPath -Force
    }

    # same version (seg7 placeholder/empty/equal) -> no update
    if ([string]::IsNullOrEmpty($responseVersion) -or $responseVersion -eq $Placeholder -or $responseVersion -eq $localVersion) {
        [Console]::Out.WriteLine('SYNC_STATUS=UNCHANGED')
        [Console]::Out.WriteLine("CONFIG_VERSION=$localVersion")
        exit 0
    }

    if ($tags -eq $Placeholder) { $tags = '' }
    if ($banks -eq $Placeholder) { $banks = '' }
    if ($regions -eq $Placeholder) { $regions = '' }
    if ([string]::IsNullOrEmpty($tags)) { $tags = Get-DictSection $NameTag }
    if ([string]::IsNullOrEmpty($banks)) { $banks = Get-DictSection $NameBank }
    if ([string]::IsNullOrEmpty($regions)) { $regions = Get-DictSection $NameRegion }

    $content = $TitleTag + "`n" + $tags + "`n`n" + $TitleBank + "`n" + $banks + "`n`n" + $TitleRegion + "`n" + $regions + "`n"
    $dictPending = $dictPath + '.pending.' + $PID
    [System.IO.File]::WriteAllText($dictPending, $content, $utf8)
    Move-Item -LiteralPath $dictPending -Destination $dictPath -Force

    # update LOCAL_CONFIG_VERSION
    $lines = @(); $found = $false
    foreach ($line in [System.IO.File]::ReadAllLines($confPath)) {
        if ($line -match '^LOCAL_CONFIG_VERSION=') { $lines += "LOCAL_CONFIG_VERSION=$responseVersion"; $found = $true }
        else { $lines += $line }
    }
    if (-not $found) { $lines += "LOCAL_CONFIG_VERSION=$responseVersion" }
    $confPending = $confPath + '.pending.' + $PID
    [System.IO.File]::WriteAllText($confPending, ($lines -join "`n") + "`n", $utf8)
    Move-Item -LiteralPath $confPending -Destination $confPath -Force

    [Console]::Out.WriteLine('SYNC_STATUS=CHANGED')
    [Console]::Out.WriteLine("CONFIG_VERSION=$responseVersion")
    exit 0
} finally {
    if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
    if (Test-Path -LiteralPath $reqFile) { Remove-Item -LiteralPath $reqFile -Force -ErrorAction SilentlyContinue }
}
