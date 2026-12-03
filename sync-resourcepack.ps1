<#
.SYNOPSIS
    BetterModel が生成した build.zip と OvergearPack（3D武器・アイテム）を1本の統合リソースパック OvergearPack.zip へまとめ、
    client-pack/files/resourcepacks/ およびローカル Minecraft resourcepacks フォルダへ同期します。
#>

$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$betterModelZip = Join-Path $repoRoot "server\plugins\BetterModel\build.zip"
$overgearPackDir = Join-Path $repoRoot "client-pack\files\resourcepacks\OvergearPack"
$stagingDir = Join-Path $env:TEMP "OvergearPack_Build_$([System.Guid]::NewGuid().ToString('N'))"
$outputZip = Join-Path $repoRoot "client-pack\files\resourcepacks\OvergearPack.zip"

New-Item -ItemType Directory -Path $stagingDir -Force | Out-Null

try {
    # 1. BetterModel の build.zip を先に展開（3Dボス・独自Mobのモデル＆テクスチャ）
    if (Test-Path $betterModelZip) {
        Expand-Archive -Path $betterModelZip -DestinationPath $stagingDir -Force
        Write-Host "[OK] BetterModel build.zip を展開しました" -ForegroundColor Cyan
    } else {
        Write-Warning "BetterModel build.zip が見つかりません: $betterModelZip"
    }

    # 2. OvergearPack（3D武器・アイテム・pack.mcmeta）を上書きマージ
    if (Test-Path $overgearPackDir) {
        Copy-Item -Path (Join-Path $overgearPackDir "*") -Destination $stagingDir -Recurse -Force
        Write-Host "[OK] OvergearPack（3Dアイテム・武器）を統合しました" -ForegroundColor Cyan
    }

    # 3. 統合済み OvergearPack.zip を作成
    if (Test-Path $outputZip) {
        Remove-Item $outputZip -Force
    }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [System.IO.Compression.ZipFile]::CreateFromDirectory($stagingDir, $outputZip, [System.IO.Compression.CompressionLevel]::Optimal, $false)
    Write-Host "[OK] 統合リソースパックを生成しました: $outputZip ($((Get-Item $outputZip).Length) bytes)" -ForegroundColor Green

    # 4. ローカルの Minecraft / OvergearLauncher resourcepacks へも自動コピー（ZIP + 既存OvergearPackフォルダ同期）
    $localTargets = @(
        (Join-Path $env:APPDATA ".minecraft\resourcepacks"),
        (Join-Path $env:APPDATA "OvergearFrontier\minecraft\resourcepacks"),
        (Join-Path $env:LOCALAPPDATA "OvergearFrontier\minecraft\resourcepacks")
    )
    foreach ($dir in $localTargets) {
        if (Test-Path $dir) {
            Copy-Item -Path $outputZip -Destination (Join-Path $dir "OvergearPack.zip") -Force
            Write-Host "[OK] ローカルZIP配置: $(Join-Path $dir 'OvergearPack.zip')" -ForegroundColor Green
            $folderTarget = Join-Path $dir "OvergearPack"
            if (Test-Path $folderTarget) {
                Copy-Item -Path (Join-Path $stagingDir "*") -Destination $folderTarget -Recurse -Force
                Write-Host "[OK] 既存フォルダ同期: $folderTarget" -ForegroundColor Green
            }
        }
    }
}
finally {
    if (Test-Path $stagingDir) {
        Remove-Item $stagingDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}
