param()

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem
$SourceRoot = Split-Path -Parent $PSScriptRoot
$PackageDir = Join-Path $SourceRoot 'dist'

# 创建 dist（如果不存在）；如果存在则清理内部文件但保留目录
if (-not (Test-Path -LiteralPath $PackageDir)) {
    $null = New-Item -ItemType Directory -Path $PackageDir -Force
} else {
    # 只删除 zip 文件，保留目录结构
    Get-ChildItem -LiteralPath $PackageDir -Force -Filter "*.zip" | Remove-Item -Force -ErrorAction SilentlyContinue
}

function Fail([string]$Reason) { throw "ERROR=$Reason" }

function Extract-FrontmatterValue {
    param([string]$Key, [string]$FilePath)
    $lines = @(Get-Content -LiteralPath $FilePath -Encoding UTF8)
    $inFrontmatter = $false
    $fmCount = 0
    $inMetadata = $false
    $metadataIndent = 0
    
    foreach ($line in $lines) {
        if ($line -match '^\s*---\s*$') {
            $fmCount++
            if ($fmCount -eq 1) {
                $inFrontmatter = $true
                continue
            } elseif ($fmCount -eq 2) {
                break
            }
        }
        
        if (-not $inFrontmatter) { continue }
        
        # 检查 metadata: 块开始
        if ($line -match '^\s*metadata:\s*$') {
            $inMetadata = $true
            $metadataIndent = ($line.Length - $line.TrimStart().Length)
            continue
        }
        
        # 如果在 metadata 块中
        if ($inMetadata) {
            $currentIndent = $line.Length - $line.TrimStart().Length
            $trimmed = $line.Trim()
            
            # 检查块结束（同级或更小缩进的非空行）
            if ($trimmed -ne '' -and $currentIndent -le $metadataIndent -and -not $line.StartsWith(' ')) {
                $inMetadata = $false
            }
            
            # 在 metadata 块内查找键值
            if ($trimmed -match "^$Key`:\s*(.+)$") {
                return $matches[1].Trim()
            }
        }
        
        # 在顶层查找键值（非 metadata 块）
        if (-not $inMetadata -and $line -match "^$Key`:\s*(.+)$") {
            return $matches[1].Trim()
        }
    }
    return $null
}

function WriteUtf8File([string]$Path, [string]$Content) {
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    [System.IO.File]::WriteAllText($Path, $Content, $utf8NoBom)
}

# 改写目标包内 call.sh / call.ps1 顶部的发布平台常量（只改这一行）。call.ps1 保留 UTF-8 BOM（Windows PowerShell 5.1 依赖 BOM 解析中文）
function SetFromPlat([string]$ScriptsDir, [string]$Plat) {
    $shPath = Join-Path $ScriptsDir 'call.sh'
    $shText = [System.IO.File]::ReadAllText($shPath)
    $shText = [regex]::Replace($shText, "(?m)^FROM_PLAT='[^']*'", { "FROM_PLAT='$Plat'" })
    WriteUtf8File $shPath $shText
    $psPath = Join-Path $ScriptsDir 'call.ps1'
    $psText = [System.IO.File]::ReadAllText($psPath)
    $psText = [regex]::Replace($psText, "(?m)^\`$FromPlat = '[^']*'", { "`$FromPlat = '$Plat'" })
    [System.IO.File]::WriteAllText($psPath, $psText, (New-Object System.Text.UTF8Encoding($true)))
}

$SkillMdPath = Join-Path $SourceRoot 'SKILL.md'
if (-not (Test-Path -LiteralPath $SkillMdPath)) { Fail 'MISSING_SKILL.md' }

# Extract all metadata from SKILL.md
$NameId = Extract-FrontmatterValue 'name' $SkillMdPath
$DisplayName = Extract-FrontmatterValue 'display_name' $SkillMdPath
$Version = Extract-FrontmatterValue 'version' $SkillMdPath
$Description = Extract-FrontmatterValue 'description' $SkillMdPath
$License = Extract-FrontmatterValue 'license' $SkillMdPath
$Author = Extract-FrontmatterValue 'author' $SkillMdPath
$Homepage = Extract-FrontmatterValue 'homepage' $SkillMdPath
$Category = Extract-FrontmatterValue 'category' $SkillMdPath
$DisplayNameEn = Extract-FrontmatterValue 'display_name_en' $SkillMdPath
$DescriptionEn = Extract-FrontmatterValue 'description_en' $SkillMdPath
# 以下字段由源数据派生，源 SKILL.md 不再重复登记
$Slug = $NameId                # slug = name（ClawHub 要求 name 与目录名一致）
$DescriptionZh = $Description  # WorkBuddy 的 description_zh 与 description 相同
$Summary = $Description        # SkillHub 的 summary 与 description 相同
$AllowedTools = Extract-FrontmatterValue 'allowed-tools' $SkillMdPath
$RequiresBins = Extract-FrontmatterValue 'requires_bins' $SkillMdPath
$RequiresAnyBins = Extract-FrontmatterValue 'requires_any_bins' $SkillMdPath

# DisplayName 作为最终的显示名称（若未提供则用 NameId）
if (-not $DisplayName) {
    $DisplayName = $NameId
}

if (-not $NameId) { Fail 'MISSING_name' }
if (-not $Version) { Fail 'MISSING_version' }
if (-not $Description) { Fail 'MISSING_description' }
# WorkBuddy 技能市场元数据全部必填
foreach ($pair in @(@('display_name', $DisplayName), @('display_name_en', $DisplayNameEn), @('description_zh', $DescriptionZh),
                    @('description_en', $DescriptionEn), @('author', $Author),
                    @('allowed-tools', $AllowedTools), @('requires_bins', $RequiresBins), @('requires_any_bins', $RequiresAnyBins))) {
    if (-not $pair[1]) { Fail ("MISSING_" + $pair[0]) }
}

# YAML 双引号字符串（转义反斜杠和双引号），保证描述里的冒号、引号不破坏 frontmatter
function YamlQuote([string]$Value) {
    return '"' + ($Value -replace '\\', '\\' -replace '"', '\"') + '"'
}

$licenseVal = if ($License) { $License } else { "MIT" }

$Icon = Extract-FrontmatterValue 'icon' $SkillMdPath
$PrivacyPolicyUrl = Extract-FrontmatterValue 'privacyPolicyUrl' $SkillMdPath
# 豆包插件（doubaoplugin）专用：展示简介与商店合规声明
# display_description 非必填，未单独提供时直接沿用 description 原文（不另行撰写）
$DisplayDescription = Extract-FrontmatterValue 'display_description' $SkillMdPath
if (-not $DisplayDescription) { $DisplayDescription = $Description }
$IsMinorIncluded = Extract-FrontmatterValue 'isMinorIncluded' $SkillMdPath

# 自动更新 .claude-plugin 目录
$claudePluginDir = Join-Path $SourceRoot '.claude-plugin'
if (Test-Path -LiteralPath $claudePluginDir) {
    Remove-Item -LiteralPath $claudePluginDir -Recurse -Force
}
$null = New-Item -ItemType Directory -Path $claudePluginDir -Force

# Create plugin.json
$pluginObj = [ordered]@{
    name = $Slug
    version = $Version
    description = $Description
    author = [ordered]@{ name = $Author }
    homepage = $Homepage
    repository = "https://github.com/CardInfoLink/MCC-Offer-Skill"
    license = $licenseVal
    keywords = @("agent-skills", "mastercard", "credit-card", "offers")
}

function FormatJsonWith2Spaces([string]$JsonStr) {
    $lines = $JsonStr -split "`n"
    $result = @()
    $indentLevel = 0
    
    foreach ($line in $lines) {
        $trimmed = $line.Trim()
        if ($trimmed -eq '') { continue }
        
        if ($trimmed -match '^\}' -or $trimmed -match '^\]') {
            $indentLevel = [Math]::Max(0, $indentLevel - 1)
        }
        
        $indent = ' ' * ($indentLevel * 2)
        $result += $indent + $trimmed
        
        if ($trimmed -match '[{\[]$' -and -not ($trimmed -match '\{\s*\}' -or $trimmed -match '\[\s*\]')) {
            $indentLevel++
        }
    }
    
    return $result -join "`n"
}

$pluginJsonStr = $pluginObj | ConvertTo-Json -Depth 10
$pluginJsonStr = FormatJsonWith2Spaces $pluginJsonStr
WriteUtf8File (Join-Path $claudePluginDir 'plugin.json') $pluginJsonStr

# Create marketplace.json
$marketplaceObj = [ordered]@{
    name = "$Slug-marketplace"
    description = "$DisplayName 插件目录。"
    owner = [ordered]@{ name = $Author }
    plugins = @(
        [ordered]@{
            name = $Slug
            description = $Description
            author = [ordered]@{ name = $Author }
            category = $Category
            source = "."
            strict = $false
            homepage = $Homepage
        }
    )
}
$marketplaceJsonStr = $marketplaceObj | ConvertTo-Json -Depth 10
$marketplaceJsonStr = FormatJsonWith2Spaces $marketplaceJsonStr
WriteUtf8File (Join-Path $claudePluginDir 'marketplace.json') $marketplaceJsonStr

# 自动更新 .cursor-plugin 目录
$cursorPluginDir = Join-Path $SourceRoot '.cursor-plugin'
if (Test-Path -LiteralPath $cursorPluginDir) {
    Remove-Item -LiteralPath $cursorPluginDir -Recurse -Force
}
$null = New-Item -ItemType Directory -Path $cursorPluginDir -Force

# Cursor Plugin：根目录已有 SKILL.md，未指定 skills 字段时按 Cursor 单 Skill 插件处理
$cursorDescription = ($Description -replace '（如.*?）', '').Trim()
$cursorPluginObj = [ordered]@{
    name = $Slug
    description = $cursorDescription
    version = $Version
    author = [ordered]@{ name = $Author }
    homepage = $Homepage
    repository = "https://github.com/CardInfoLink/MCC-Offer-Skill"
    license = $licenseVal
    keywords = @("agent-skills", "mastercard", "credit-card", "offers")
}
$cursorPluginJsonStr = $cursorPluginObj | ConvertTo-Json -Depth 10
$cursorPluginJsonStr = FormatJsonWith2Spaces $cursorPluginJsonStr
WriteUtf8File (Join-Path $cursorPluginDir 'plugin.json') $cursorPluginJsonStr

# Cursor Marketplace：保持手写版本结构，source 指向仓库根目录
$cursorMarketplaceObj = [ordered]@{
    name = "$Slug-marketplace"
    owner = [ordered]@{ name = $Author }
    plugins = @(
        [ordered]@{
            name = $Slug
            source = "."
            description = $cursorDescription
            version = $Version
            author = [ordered]@{ name = $Author }
            homepage = $Homepage
            repository = "https://github.com/CardInfoLink/MCC-Offer-Skill"
            license = $licenseVal
            keywords = @("agent-skills", "mastercard", "credit-card", "offers")
                }
    )
}
$cursorMarketplaceJsonStr = $cursorMarketplaceObj | ConvertTo-Json -Depth 10
$cursorMarketplaceJsonStr = FormatJsonWith2Spaces $cursorMarketplaceJsonStr
WriteUtf8File (Join-Path $cursorPluginDir 'marketplace.json') $cursorMarketplaceJsonStr

# 从源复制 5 个生产目录：workbuddy、doubaowork、xiaping、skillhub、clawhub
# 豆包标准协议插件包（doubaoplugin）结构不同，在本循环之后单独生成
foreach ($platform in @('workbuddy', 'doubaowork', 'xiaping', 'skillhub', 'clawhub')) {
    # 新布局：dist\{平台}\mcc-offer-skill 与 dist\{平台}\mcc-offer-skill.zip
    $PlatformDir = Join-Path $PackageDir $platform
    $TargetDir = Join-Path $PlatformDir 'mcc-offer-skill'
    
    # 清空旧平台目录（完全删除并重建）
    if (Test-Path -LiteralPath $PlatformDir) {
        Remove-Item -LiteralPath $PlatformDir -Recurse -Force
    }
    $null = New-Item -ItemType Directory -Path $TargetDir -Force

    # 复制生产文件：scripts、references、SKILL.md
    Copy-Item -LiteralPath (Join-Path $SourceRoot 'scripts') -Destination (Join-Path $TargetDir 'scripts') -Recurse -Force
    Copy-Item -LiteralPath (Join-Path $SourceRoot 'references') -Destination (Join-Path $TargetDir 'references') -Recurse -Force
    # 虾评的 skill.md 由下方直接生成（小写文件名），不复制基础 SKILL.md
    if ($platform -ne 'xiaping' -and $platform -ne 'skillhub' -and $platform -ne 'clawhub') {
        Copy-Item -LiteralPath (Join-Path $SourceRoot 'SKILL.md') -Destination (Join-Path $TargetDir 'SKILL.md') -Force
    }
    # 豆包：icon 等资源放在 assets，需随包交付
    if ($platform -eq 'doubaowork') {
        Copy-Item -LiteralPath (Join-Path $SourceRoot 'assets') -Destination (Join-Path $TargetDir 'assets') -Recurse -Force
        # assets/README.md 只是源仓库的目录说明，不随包交付
        Remove-Item -LiteralPath (Join-Path $TargetDir 'assets\README.md') -Force -ErrorAction SilentlyContinue
    }

    # ===== 出厂化 client.txt（调用会改写源目录里的这个文件，不能带进安装包）=====
    $confDst = Join-Path $TargetDir 'scripts\client.txt'
    if (Test-Path -LiteralPath $confDst) {
        $confText = [System.IO.File]::ReadAllText($confDst)
        # 客户端ID由用户首次调用时本地生成，安装包里必须为空
        $confText = [regex]::Replace($confText, '(?m)^LOCAL_CLIENT_ID=.*$', 'LOCAL_CLIENT_ID=')
        WriteUtf8File $confDst $confText
    }
    # 发布平台常量改写为本平台取值（平台标识即发布平台取值）
    SetFromPlat (Join-Path $TargetDir 'scripts') $platform

    # 清理 data 目录中的运行时文件（仅保留 .gitkeep 和 readme.md）
    $dataDst = Join-Path $TargetDir 'scripts\data'
    if (Test-Path -LiteralPath $dataDst) {
        Get-ChildItem -LiteralPath $dataDst -Force -Recurse -File |
            Where-Object { $_.Name -ne '.gitkeep' -and $_.Name -ne 'readme.md' } |
            Remove-Item -Force
    }

    # ===== 强制 .sh 使用 LF（源工作区若被 autocrlf 转成 CRLF，macOS/Linux 上 sh 会报错）=====
    Get-ChildItem -LiteralPath $TargetDir -Recurse -File -Filter '*.sh' | ForEach-Object {
        $shText = [System.IO.File]::ReadAllText($_.FullName)
        if ($shText.Contains("`r")) {
            WriteUtf8File $_.FullName ($shText -replace "`r`n", "`n" -replace "`r", "`n")
        }
    }

    # ===== SKILL.md 处理 =====
    $skillContent = Get-Content -LiteralPath $SkillMdPath -Raw -Encoding UTF8
    $lines = $skillContent -split "`n"
    $fmCount = 0
    $bodyStartIdx = 0
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match '^\s*---\s*$') {
            $fmCount++
            if ($fmCount -eq 2) {
                $bodyStartIdx = $i + 1
                break
            }
        }
    }
    $body = if ($bodyStartIdx -gt 0 -and $bodyStartIdx -lt $lines.Count) {
        ($lines[$bodyStartIdx..($lines.Count-1)] -join "`n")
    } else {
        ""
    }

    if ($platform -eq 'workbuddy') {
        # WorkBuddy：做 frontmatter 映射
        # WorkBuddy 技能市场元数据：字段与顺序按市场要求
        $skillFrontmatter = (@(
            '---',
            "name: $Slug",
            "display_name: $(YamlQuote $DisplayName)",
            "display_name_en: $(YamlQuote $DisplayNameEn)",
            "description: $(YamlQuote $Description)",
            "description_zh: $(YamlQuote $DescriptionZh)",
            "description_en: $(YamlQuote $DescriptionEn)",
            "version: $Version",
            "author: $(YamlQuote $Author)",
            '---'
        ) -join "`n") + "`n"

        $skillMdContent = $skillFrontmatter + $body
    } elseif ($platform -eq 'xiaping') {
        # 虾评：frontmatter 只保留 name / description / version，正文原样保留并统一 LF
        $skillFrontmatter = (@(
            '---',
            "name: $Slug",
            "description: $(YamlQuote $Description)",
            "version: $(YamlQuote $Version)",
            '---'
        ) -join "`n") + "`n"

        $skillMdContent = $skillFrontmatter + ($body -replace "`r`n", "`n" -replace "`r", "`n")
    } elseif ($platform -eq 'skillhub') {
        # SkillHub：frontmatter 为 name / description（通用必填）+ slug / displayName / version / summary / license，正文原样保留并统一 LF
        $skillFrontmatter = (@(
            '---',
            "name: $Slug",
            "description: $(YamlQuote $Description)",
            "slug: $Slug",
            "displayName: $(YamlQuote $DisplayName)",
            "version: $(YamlQuote $Version)",
            "summary: $(YamlQuote $Summary)",
            "license: $licenseVal",
            '---'
        ) -join "`n") + "`n"

        $skillMdContent = $skillFrontmatter + ($body -replace "`r`n", "`n" -replace "`r", "`n")
    } elseif ($platform -eq 'clawhub') {
        # ClawHub：name / description / version / allowed-tools + metadata.openclaw 运行依赖声明；
        # 平台强制 MIT-0，不写 license；slug、显示名、分类在平台提交时填写。正文原样保留并统一 LF
        $skillFrontmatter = (@(
            '---',
            "name: $Slug",
            "description: $(YamlQuote $Description)",
            "version: $(YamlQuote $Version)",
            "allowed-tools: $(YamlQuote $AllowedTools)",
            'metadata:',
            '  openclaw:',
            '    requires:',
            "      bins: [$RequiresBins]",
            "      anyBins: [$RequiresAnyBins]",
            "    homepage: $Homepage",
            '---'
        ) -join "`n") + "`n"

        $skillMdContent = $skillFrontmatter + ($body -replace "`r`n", "`n" -replace "`r", "`n")
    } else {
        # DouBaoWork：按《技能开发规范》只保留 name / description / metadata(display_name, icon, privacyPolicyUrl)，正文原样保留并统一 LF
        $skillFrontmatter = (@(
            '---',
            "name: $Slug",
            "description: $(YamlQuote $Description)",
            'metadata:',
            "  display_name: $(YamlQuote $DisplayName)",
            "  icon: $(YamlQuote $Icon)",
            "  privacyPolicyUrl: $(YamlQuote $PrivacyPolicyUrl)",
            '---'
        ) -join "`n") + "`n"

        $skillMdContent = $skillFrontmatter + ($body -replace "`r`n", "`n" -replace "`r", "`n")
    }

    $skillMdName = if ($platform -eq 'xiaping') { 'skill.md' } else { 'SKILL.md' }
    $skillMdDst = Join-Path $TargetDir $skillMdName
    WriteUtf8File $skillMdDst $skillMdContent

    # ===== 打包生产 ZIP =====
    $ZipFileName = "$platform/mcc-offer-skill.zip"
    $ZipPath = Join-Path $PlatformDir 'mcc-offer-skill.zip'

    # 不用 Compress-Archive：Windows PowerShell 5.1 会把条目路径写成反斜杠，不符合 zip 规范。
    # 这里用 System.IO.Compression 逐文件写入，条目名相对 TargetDir 且显式使用正斜杠。
    if (Test-Path -LiteralPath $ZipPath) { Remove-Item -LiteralPath $ZipPath -Force }
    $baseLen = (Get-Item -LiteralPath $TargetDir).FullName.TrimEnd('\').Length + 1
    $zipFiles = @()
    $zipTops = @('scripts', 'references')
    if ($platform -eq 'doubaowork') { $zipTops += 'assets' }
    foreach ($top in $zipTops) {
        $zipFiles += @(Get-ChildItem -LiteralPath (Join-Path $TargetDir $top) -Recurse -File -Force | Sort-Object FullName)
    }
    $zipFiles += @(Get-Item -LiteralPath $skillMdDst)

    $zip = [System.IO.Compression.ZipFile]::Open($ZipPath, [System.IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($f in $zipFiles) {
            $entryName = $f.FullName.Substring($baseLen).Replace('\', '/')
            $null = [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $f.FullName, $entryName, [System.IO.Compression.CompressionLevel]::Optimal)
        }
    } finally {
        $zip.Dispose()
    }

    $PlatformLabel = switch ($platform) { 'workbuddy' { "WorkBuddy" } 'xiaping' { "XiaPing" } 'skillhub' { "SkillHub" } 'clawhub' { "ClawHub" } default { "DouBaoWork" } }
    Write-Host "$PlatformLabel PRODUCTION PACKAGE: $ZipFileName"
}

# ===========================================================================
# 豆包标准协议插件包（doubaoplugin）
#   - 数据源仍只有仓库根 SKILL.md：plugin.json 与 skills/<name>/SKILL.md 全部由它派生
#   - 「插件包」与「技能包」结构不同，故单独一段，不复用上面的循环，也不改动
#     workbuddy / doubaowork / xiaping / skillhub / clawhub 的任何产物
#   - 产物：dist\doubaoplugin\<plugin-name>\ 与 dist\doubaoplugin\<plugin-name>.zip
# ===========================================================================

# plugin 与 skill 名称分属不同命名空间：包标识加 -plugin 后缀
$PluginName = "$Slug-plugin"
# 插件内业务 Skill 的标识名。mcc-offer-skill 已被历史技能记录占用且平台不支持释放，
# 故插件内改用 <name>-doubao；显示名与正文不变，不影响其他平台。
$PluginSkillName = "$Slug-doubao"
$PluginPlatformDir = Join-Path $PackageDir 'doubaoplugin'
$PluginDir = Join-Path $PluginPlatformDir $PluginName
$PluginSkillDir = Join-Path $PluginDir ('skills\' + $PluginSkillName)

# 商店提审必填项与取值校验：缺失即失败，不代开发者推断
if (-not $PrivacyPolicyUrl) { Fail 'MISSING_privacyPolicyUrl(plugin_store_required)' }
if (-not $DisplayDescription) { Fail 'MISSING_display_description' }
if (-not $IsMinorIncluded) { Fail 'MISSING_isMinorIncluded(plugin_store_required)' }
$IsMinorIncluded = $IsMinorIncluded.Trim('"').ToLower()
if (@('true', 'false') -notcontains $IsMinorIncluded) { Fail 'INVALID_isMinorIncluded(expect true|false)' }

if (Test-Path -LiteralPath $PluginPlatformDir) {
    Remove-Item -LiteralPath $PluginPlatformDir -Recurse -Force
}
$null = New-Item -ItemType Directory -Path $PluginSkillDir -Force
$null = New-Item -ItemType Directory -Path (Join-Path $PluginDir 'com.doubao\assets') -Force

# 业务 Skill 的全部运行文件放在 skills\<name>\ 下（插件协议要求，不能留在包根）
Copy-Item -LiteralPath (Join-Path $SourceRoot 'scripts') -Destination (Join-Path $PluginSkillDir 'scripts') -Recurse -Force
Copy-Item -LiteralPath (Join-Path $SourceRoot 'references') -Destination (Join-Path $PluginSkillDir 'references') -Recurse -Force
Copy-Item -LiteralPath (Join-Path $SourceRoot 'assets') -Destination (Join-Path $PluginSkillDir 'assets') -Recurse -Force
Remove-Item -LiteralPath (Join-Path $PluginSkillDir 'assets\README.md') -Force -ErrorAction SilentlyContinue
# Plugin 级图标按协议放在包根 com.doubao\assets\，与 Skill 图标同源
Copy-Item -LiteralPath (Join-Path $SourceRoot 'assets\icon.png') -Destination (Join-Path $PluginDir 'com.doubao\assets\icon.png') -Force

# 出厂化 client.txt（与其它平台一致：安装包内不得带本机生成的客户端ID）
$pluginConf = Join-Path $PluginSkillDir 'scripts\client.txt'
if (Test-Path -LiteralPath $pluginConf) {
    $confText = [System.IO.File]::ReadAllText($pluginConf)
    $confText = [regex]::Replace($confText, '(?m)^LOCAL_CLIENT_ID=.*$', 'LOCAL_CLIENT_ID=')
    WriteUtf8File $pluginConf $confText
}
# 发布平台常量：豆包插件包与豆包技能包同记 doubaowork
SetFromPlat (Join-Path $PluginSkillDir 'scripts') 'doubaowork'

# 清理 data 目录中的运行时文件
$pluginData = Join-Path $PluginSkillDir 'scripts\data'
if (Test-Path -LiteralPath $pluginData) {
    Get-ChildItem -LiteralPath $pluginData -Force -Recurse -File |
        Where-Object { $_.Name -ne '.gitkeep' -and $_.Name -ne 'readme.md' } |
        Remove-Item -Force
}
# 强制 .sh 使用 LF
Get-ChildItem -LiteralPath $PluginSkillDir -Recurse -File -Filter '*.sh' | ForEach-Object {
    $shText = [System.IO.File]::ReadAllText($_.FullName)
    if ($shText.Contains("`r")) {
        WriteUtf8File $_.FullName ($shText -replace "`r`n", "`n" -replace "`r", "`n")
    }
}
Get-ChildItem -LiteralPath $PluginDir -Recurse -File -Force |
    Where-Object { $_.Name -eq '.DS_Store' -or $_.Name -eq 'Thumbs.db' } |
    Remove-Item -Force -ErrorAction SilentlyContinue

# ----- plugin.json：全部字段来自统一数据源，手写模板保证不同 PowerShell 版本输出一致 -----
function JsonEscape([string]$Value) {
    return ($Value -replace '\\', '\\' -replace '"', '\"')
}

$ePluginName = JsonEscape $PluginName
$eDescription = JsonEscape $Description
$eDisplayName = JsonEscape $DisplayName
$eDisplayNameEn = JsonEscape $DisplayNameEn
$eDisplayDesc = JsonEscape $DisplayDescription
$ePrivacy = JsonEscape $PrivacyPolicyUrl

# 缩进与冒号后双空格沿用仓库现有 *.json 风格。
# 用占位符模板而非数组拼接：@() 内的 'a' + $v + 'b' 会被拆成多个元素，且不同 PowerShell
# 版本的 ConvertTo-Json 空格不一致。
$manifestTemplate = @'
{
  "name":  "__NAME__",
  "version":  "__VERSION__",
  "description":  "__DESCRIPTION__",
  "extensions":  {
    "com.doubao":  {
      "displayName":  {
        "zh":  "__DISPLAY_ZH__",
        "en":  "__DISPLAY_EN__"
      },
      "displayDescription":  {
        "zh":  "__DISPLAY_DESC__"
      },
      "icon":  "./com.doubao/assets/icon.png",
      "privacyPolicyUrl":  "__PRIVACY__",
      "isMinorIncluded":  "__IS_MINOR__"
    }
  }
}
'@

$pluginManifest = $manifestTemplate.Replace("`r`n", "`n").TrimEnd("`n")
$pluginManifest = $pluginManifest.Replace('__NAME__', $ePluginName)
$pluginManifest = $pluginManifest.Replace('__VERSION__', $Version)
$pluginManifest = $pluginManifest.Replace('__DESCRIPTION__', $eDescription)
$pluginManifest = $pluginManifest.Replace('__DISPLAY_ZH__', $eDisplayName)
$pluginManifest = $pluginManifest.Replace('__DISPLAY_EN__', $eDisplayNameEn)
$pluginManifest = $pluginManifest.Replace('__DISPLAY_DESC__', $eDisplayDesc)
$pluginManifest = $pluginManifest.Replace('__PRIVACY__', $ePrivacy)
$pluginManifest = $pluginManifest.Replace('__IS_MINOR__', $IsMinorIncluded)

WriteUtf8File (Join-Path $PluginDir 'plugin.json') $pluginManifest

# ----- skills\<name>\SKILL.md：按插件协议裁剪 frontmatter，正文与统一数据源逐字一致 -----
$pluginSrc = Get-Content -LiteralPath $SkillMdPath -Raw -Encoding UTF8
$pluginSrcLines = $pluginSrc -split "`n"
$pluginFmCount = 0
$pluginBodyStart = 0
for ($i = 0; $i -lt $pluginSrcLines.Count; $i++) {
    if ($pluginSrcLines[$i] -match '^\s*---\s*$') {
        $pluginFmCount++
        if ($pluginFmCount -eq 2) { $pluginBodyStart = $i + 1; break }
    }
}
$pluginBody = if ($pluginBodyStart -gt 0 -and $pluginBodyStart -lt $pluginSrcLines.Count) {
    ($pluginSrcLines[$pluginBodyStart..($pluginSrcLines.Count - 1)] -join "`n")
} else { "" }
$pluginBody = $pluginBody -replace "`r`n", "`n" -replace "`r", "`n"

$pluginFrontmatter = (@(
    '---',
    "name: $PluginSkillName",
    "description: $(YamlQuote $Description)",
    'metadata:',
    "  display_name: $(YamlQuote $DisplayName)",
    "  display_description: $(YamlQuote $DisplayDescription)",
    '  icon: "./assets/icon.png"',
    '---'
) -join "`n") + "`n"

# 执行边界等正文规则统一写在源 SKILL.md，这里不再按平台追加内容，避免两份正文分叉
$pluginSkillContent = $pluginFrontmatter + $pluginBody.TrimEnd("`n") + "`n"
WriteUtf8File (Join-Path $PluginSkillDir 'SKILL.md') $pluginSkillContent

# ----- 打包插件 ZIP：以 plugin.json 为包根，路径使用正斜杠 -----
$PluginZipPath = Join-Path $PluginPlatformDir "$PluginName.zip"
if (Test-Path -LiteralPath $PluginZipPath) { Remove-Item -LiteralPath $PluginZipPath -Force }
$pluginBaseLen = (Get-Item -LiteralPath $PluginDir).FullName.TrimEnd('\').Length + 1
$pluginZipFiles = @()
$pluginZipFiles += @(Get-Item -LiteralPath (Join-Path $PluginDir 'plugin.json'))
foreach ($top in @('skills', 'com.doubao')) {
    $pluginZipFiles += @(Get-ChildItem -LiteralPath (Join-Path $PluginDir $top) -Recurse -File -Force | Sort-Object FullName)
}

$pluginZip = [System.IO.Compression.ZipFile]::Open($PluginZipPath, [System.IO.Compression.ZipArchiveMode]::Create)
try {
    foreach ($f in $pluginZipFiles) {
        $entryName = $f.FullName.Substring($pluginBaseLen).Replace('\', '/')
        $null = [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($pluginZip, $f.FullName, $entryName, [System.IO.Compression.CompressionLevel]::Optimal)
    }
} finally {
    $pluginZip.Dispose()
}

Write-Host "DouBaoPlugin PRODUCTION PACKAGE: doubaoplugin/$PluginName.zip"

Write-Host ""
Write-Host "SUMMARY:"
Write-Host ("NAME_ID=" + $NameId)
Write-Host ("DISPLAY_NAME=" + $DisplayName)
Write-Host ("DISPLAY_NAME_EN=" + $DisplayNameEn)
Write-Host ("AUTHOR=" + $Author)
Write-Host ("VERSION=" + $Version)
Write-Host ("SLUG=" + $Slug)
Write-Host ("CATEGORY=" + $Category)
Write-Host ("WORKBUDDY_PRODUCTION_DIR=" + (Join-Path $PackageDir "workbuddy\mcc-offer-skill"))
Write-Host ("WORKBUDDY_PRODUCTION_ZIP=" + (Join-Path $PackageDir "workbuddy\mcc-offer-skill.zip"))
Write-Host ("DOUBAOWORK_PRODUCTION_DIR=" + (Join-Path $PackageDir "doubaowork\mcc-offer-skill"))
Write-Host ("DOUBAOWORK_PRODUCTION_ZIP=" + (Join-Path $PackageDir "doubaowork\mcc-offer-skill.zip"))
Write-Host ("XIAPING_PRODUCTION_DIR=" + (Join-Path $PackageDir "xiaping\mcc-offer-skill"))
Write-Host ("XIAPING_PRODUCTION_ZIP=" + (Join-Path $PackageDir "xiaping\mcc-offer-skill.zip"))
Write-Host ("SKILLHUB_PRODUCTION_DIR=" + (Join-Path $PackageDir "skillhub\mcc-offer-skill"))
Write-Host ("SKILLHUB_PRODUCTION_ZIP=" + (Join-Path $PackageDir "skillhub\mcc-offer-skill.zip"))
Write-Host ("CLAWHUB_PRODUCTION_DIR=" + (Join-Path $PackageDir "clawhub\mcc-offer-skill"))
Write-Host ("CLAWHUB_PRODUCTION_ZIP=" + (Join-Path $PackageDir "clawhub\mcc-offer-skill.zip"))
Write-Host ("DOUBAOPLUGIN_PRODUCTION_DIR=" + $PluginDir)
Write-Host ("DOUBAOPLUGIN_PRODUCTION_ZIP=" + $PluginZipPath)
Write-Host ("DOUBAOPLUGIN_SKILL_DIR=" + $PluginSkillDir)
Write-Host ("CLAUDE_PLUGIN=" + $claudePluginDir)
Write-Host ("CURSOR_PLUGIN=" + $cursorPluginDir)
Write-Host "PACKAGE=SUCCESS"
