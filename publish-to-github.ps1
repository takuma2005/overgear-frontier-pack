<#
.SYNOPSIS
    client-pack の最新内容をマニフェスト化し、GitHub の配信リポジトリへ自動公開します。
.DESCRIPTION
    1. sync-resourcepack.ps1 があれば統合リソースパック (OvergearPack.zip) を最新化
    2. build-manifest.ps1 で GitHub Raw URL 付きの manifest.json を再生成
    3. 変更を自動で git add / commit / push し、全参加者のランチャーへ配信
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
        Write-Host "[1/3] リソースパックを最新化しています..." -ForegroundColor Cyan
        & $syncRpScript
    }

    # 2. manifest.json の再生成
    Write-Host "[2/3] manifest.json を生成しています..." -ForegroundColor Cyan
    & $buildManifestScript

    # 3. Git コミット & GitHub へ push
    Write-Host "[3/3] GitHub 配信リポジトリへ公開しています..." -ForegroundColor Cyan
    git add -A

    $status = git status --porcelain
    if ([string]::IsNullOrWhiteSpace($status)) {
        Write-Host "[OK] 変更はありません。GitHub 上の配信内容はすでに最新です。" -ForegroundColor Green
        return
    }

    if ([string]::IsNullOrWhiteSpace($Message)) {
        $config = Get-Content -Path (Join-Path $scriptDir "pack-config.json") -Raw -Encoding UTF8 | ConvertFrom-Json
        $timestamp = (Get-Date).ToString("yyyy-MM-dd HH:mm")
        $Message = "Update client pack v$($config.packVersion) ($timestamp)"
    }

    git commit -m $Message
    git push origin main

    Write-Host ""
    Write-Host "[完了] GitHub への配信公開が完了しました！" -ForegroundColor Green
    Write-Host "       マニフェストURL: https://raw.githubusercontent.com/takuma2005/overgear-frontier-pack/main/manifest.json" -ForegroundColor Yellow
}
finally {
    Pop-Location
}
