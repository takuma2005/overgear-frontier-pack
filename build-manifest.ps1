<#
.SYNOPSIS
    client-pack/files 内の全ファイルをスキャンし、SHA-256 ハッシュ付きの manifest.json を生成します。
.DESCRIPTION
    運営者が MOD や設定ファイルを追加・更新・削除したあとにこのスクリプトを実行し、
    GitHub へ push するだけで全参加者のランチャーに最新環境が自動同期されます。
#>

param(
    [string]$BaseUrlOverride = ""
)

$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$configPath = Join-Path $scriptDir "pack-config.json"
$filesDir = Join-Path $scriptDir "files"
$manifestPath = Join-Path $scriptDir "manifest.json"

if (-not (Test-Path $configPath)) {
    throw "pack-config.json が見つかりません: $configPath"
}

# 配布ファイル用ディレクトリが存在しない場合は作成
if (-not (Test-Path $filesDir)) {
    New-Item -ItemType Directory -Path $filesDir -Force | Out-Null
}

$config = Get-Content -Path $configPath -Raw -Encoding UTF8 | ConvertFrom-Json
$baseUrl = if ([string]::IsNullOrWhiteSpace($BaseUrlOverride)) { $config.baseDownloadUrl } else { $BaseUrlOverride }
$baseUrl = $baseUrl.TrimEnd('/')

$preserveSet = @{}
if ($config.preserveIfExists) {
    foreach ($p in $config.preserveIfExists) {
        $preserveSet[$p.Replace('\', '/')] = $true
    }
}

$fileEntries = @()
$allFiles = Get-ChildItem -Path $filesDir -File -Recurse | Where-Object {
    $_.Name -ne ".gitkeep" -and $_.Name -ne "README.txt"
}

function Get-Sha256Hex([string]$FilePath) {
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $stream = [System.IO.File]::OpenRead($FilePath)
        try {
            $hashBytes = $sha.ComputeHash($stream)
            return ([System.BitConverter]::ToString($hashBytes) -replace '-', '').ToLowerInvariant()
        }
        finally {
            $stream.Dispose()
        }
    }
    finally {
        $sha.Dispose()
    }
}

foreach ($file in $allFiles) {
    $relativePath = $file.FullName.Substring($filesDir.Length).TrimStart('\', '/').Replace('\', '/')
    $hash = Get-Sha256Hex -FilePath $file.FullName

    # URL パスセグメントごとにエスケープして安全なダウンロードURLを構築
    $encodedSegments = ($relativePath -split '/') | ForEach-Object { [System.Uri]::EscapeDataString($_) }
    $downloadUrl = "$baseUrl/" + ($encodedSegments -join '/')

    $fileEntries += [ordered]@{
        path             = $relativePath
        url              = $downloadUrl
        sha256           = $hash
        size             = [long]$file.Length
        preserveIfExists = [bool]($preserveSet.ContainsKey($relativePath))
    }
}

$manifest = [ordered]@{
    schemaVersion       = 1
    packName            = $config.packName
    packVersion         = $config.packVersion
    generatedAt         = (Get-Date).ToString("yyyy-MM-ddTHH:mm:ssK")
    minecraftVersion    = $config.minecraftVersion
    modLoader           = $config.modLoader
    fabricLoaderVersion = $config.fabricLoaderVersion
    serverAddress       = $config.serverAddress
    announcement        = $config.announcement
    managedDirectories  = @($config.managedDirectories)
    files               = @($fileEntries)
}

$json = $manifest | ConvertTo-Json -Depth 10
[System.IO.File]::WriteAllText($manifestPath, $json, [System.Text.UTF8Encoding]::new($false))

Write-Host "[OK] manifest.json を生成しました ($($fileEntries.Count) ファイル)" -ForegroundColor Green
Write-Host "     出力先: $manifestPath"
Write-Host "     配信元: $baseUrl"
