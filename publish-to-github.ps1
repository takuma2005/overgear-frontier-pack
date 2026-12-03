<#
.SYNOPSIS
    client-pack の最新内容をマニフェスト化し、GitHub の配信リポジトリへ自動公開します。
.DESCRIPTION
    1. sync-resourcepack.ps1 があれば統合リソースパック (OvergearPack.zip) を最新化
    2. build-manifest.ps1 で GitHub Raw URL 付きの manifest.json を再生成
    3. 変更を自動で git add / commit / push し、全参加者のランチャーへ配信
    4. server/server.properties の強制リソースパック設定（URL・SHA-1・必須化）を最新へ自動同期
#>

param(
    [string]$Message = "",
    [switch]$SkipResourcePackSync
)

$ErrorActionPreference = "Stop"

$scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$syncRpScript = Join-Path $scriptDir "sync-resourcepack.ps1"
$buildManifestScript = Join-Path $scriptDir "build-manifest.ps1"

Push-Location $scriptDir
try {
    # 1. リソースパック統合（BetterModel + OvergearPack）
    if (-not $SkipResourcePackSync -and (Test-Path $syncRpScript)) {
        Write-Host "[1/4] リソースパックを最新化しています..." -ForegroundColor Cyan
        & $syncRpScript
    }

    # 2. manifest.json の再生成
    Write-Host "[2/4] manifest.json を生成しています..." -ForegroundColor Cyan
    & $buildManifestScript

    # 3. Git コミット & GitHub へ push
    Write-Host "[3/4] GitHub 配信リポジトリへ公開しています..." -ForegroundColor Cyan
    git add -A

    $status = git status --porcelain
    if ([string]::IsNullOrWhiteSpace($status)) {
        Write-Host "[OK] 変更はありません。GitHub 上の配信内容はすでに最新です。" -ForegroundColor Green
    } else {
        if ([string]::IsNullOrWhiteSpace($Message)) {
            $config = Get-Content -Path (Join-Path $scriptDir "pack-config.json") -Raw -Encoding UTF8 | ConvertFrom-Json
            $timestamp = (Get-Date).ToString("yyyy-MM-dd HH:mm")
            $Message = "Update client pack v$($config.packVersion) ($timestamp)"
        }

        git commit -m $Message
        git push origin main
    }

    # 4. サーバー側 server.properties の強制リソースパック設定を最新コミット＆SHA-1へ自動同期
    Write-Host "[4/4] サーバー側 server.properties の強制リソースパック設定を同期しています..." -ForegroundColor Cyan
    $repoRoot = Split-Path -Parent $scriptDir
    $serverPropsPath = Join-Path $repoRoot "server\server.properties"
    $rpZipPath = Join-Path $scriptDir "files\resourcepacks\OvergearPack.zip"

    if ((Test-Path $serverPropsPath) -and (Test-Path $rpZipPath)) {
        $commitSha = (git rev-parse HEAD).Trim()
        $rpSha1 = (Get-FileHash -Path $rpZipPath -Algorithm SHA1).Hash.ToLowerInvariant()
        $rpUrl = "https://raw.githubusercontent.com/takuma2005/overgear-frontier-pack/$commitSha/files/resourcepacks/OvergearPack.zip"
        $escapedRpUrl = $rpUrl.Replace(":", "\:")
        $rpUuid = "6f766572-6765-4172-8000-000000000001"
        $rpPrompt = '{"text":"OVERGEAR FRONTIER 専用3Dリソースパックを適用します（参加には適用が必要です）","color":"gold"}'

        $propsLines = [System.IO.File]::ReadAllLines($serverPropsPath, [System.Text.UTF8Encoding]::new($false))
        $updates = [ordered]@{
            "require-resource-pack" = "true"
            "resource-pack"         = $escapedRpUrl
            "resource-pack-id"      = $rpUuid
            "resource-pack-prompt"  = $rpPrompt
            "resource-pack-sha1"    = $rpSha1
        }
        $seen = @{}
        $newLines = New-Object System.Collections.Generic.List[string]
        foreach ($line in $propsLines) {
            $matched = $false
            foreach ($key in $updates.Keys) {
                if ($line -match "^$([regex]::Escape($key))=") {
                    $newLines.Add("$key=$($updates[$key])")
                    $seen[$key] = $true
                    $matched = $true
                    break
                }
            }
            if (-not $matched) {
                $newLines.Add($line)
            }
        }
        foreach ($key in $updates.Keys) {
            if (-not $seen.ContainsKey($key)) {
                $newLines.Add("$key=$($updates[$key])")
            }
        }

        [System.IO.File]::WriteAllLines($serverPropsPath, $newLines, [System.Text.UTF8Encoding]::new($false))
        Write-Host "[OK] server.properties を最新リソースパックへ同期しました (SHA-1: $rpSha1)" -ForegroundColor Green
    } else {
        Write-Warning "server.properties または OvergearPack.zip が見つからないためサーバー設定同期をスキップしました。"
    }

    Write-Host ""
    Write-Host "[完了] GitHub への配信公開とサーバー設定同期が完了しました！" -ForegroundColor Green
    Write-Host "       マニフェストURL: https://raw.githubusercontent.com/takuma2005/overgear-frontier-pack/main/manifest.json" -ForegroundColor Yellow
}
finally {
    Pop-Location
}
