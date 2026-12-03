<#
.SYNOPSIS
    BetterModel が生成した build.zip と OvergearPack（3D武器・アイテム）を1本の統合リソースパック OvergearPack.zip へまとめ、
    client-pack/files/resourcepacks/ およびローカル Minecraft resourcepacks フォルダへ同期します。
.DESCRIPTION
    エントリの並び順とタイムスタンプを固定した決定論的 (Deterministic) ZIP を生成するため、
    中身に変更がない限り SHA-256 ハッシュが変化せず、不要な再配信や Git 肥大化を防ぎます。
#>

$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$betterModelZip = Join-Path $repoRoot "server\plugins\BetterModel\build.zip"
$overgearPackDir = Join-Path $repoRoot "client-pack\files\resourcepacks\OvergearPack"
$stagingDir = Join-Path $env:TEMP "OvergearPack_Build_$([System.Guid]::NewGuid().ToString('N'))"
$outputZip = Join-Path $repoRoot "client-pack\files\resourcepacks\OvergearPack.zip"
$tempZip = Join-Path $env:TEMP "OvergearPack_Temp_$([System.Guid]::NewGuid().ToString('N')).zip"

New-Item -ItemType Directory -Path $stagingDir -Force | Out-Null

function New-DeterministicZip {
    param(
        [string]$SourceDir,
        [string]$DestinationZip
    )

    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem

    if (Test-Path $DestinationZip) {
        Remove-Item $DestinationZip -Force
    }

    $fixedTimestamp = [DateTimeOffset]::new(2026, 1, 1, 0, 0, 0, [TimeSpan]::Zero)
    $rootFull = [System.IO.Path]::GetFullPath($SourceDir).TrimEnd('\', '/')

    # 全ファイルを相対パス（小文字・Ordinal）で決定論的にソート
    $files = Get-ChildItem -Path $rootFull -File -Recurse | Sort-Object {
        $_.FullName.Substring($rootFull.Length).TrimStart('\', '/').Replace('\', '/')
    }

    $fileStream = [System.IO.File]::Open($DestinationZip, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write, [System.IO.FileShare]::None)
    try {
        $archive = [System.IO.Compression.ZipArchive]::new($fileStream, [System.IO.Compression.ZipArchiveMode]::Create, $false)
        try {
            foreach ($file in $files) {
                $entryName = $file.FullName.Substring($rootFull.Length).TrimStart('\', '/').Replace('\', '/')
                $entry = $archive.CreateEntry($entryName, [System.IO.Compression.CompressionLevel]::Optimal)
                $entry.LastWriteTime = $fixedTimestamp

                $entryStream = $entry.Open()
                try {
                    $inputStream = [System.IO.File]::OpenRead($file.FullName)
                    try {
                        $inputStream.CopyTo($entryStream)
                    }
                    finally {
                        $inputStream.Dispose()
                    }
                }
                finally {
                    $entryStream.Dispose()
                }
            }
        }
        finally {
            $archive.Dispose()
        }
    }
    finally {
        $fileStream.Dispose()
    }
}

function Get-FileSha256([string]$Path) {
    if (-not (Test-Path $Path)) { return "" }
    return (Get-FileHash -Path $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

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

    # 3. 決定論的 ZIP を一時生成し、ハッシュが変わった場合のみ出力先を更新
    New-DeterministicZip -SourceDir $stagingDir -DestinationZip $tempZip

    $oldHash = Get-FileSha256 -Path $outputZip
    $newHash = Get-FileSha256 -Path $tempZip

    if ($oldHash -eq $newHash) {
        Write-Host "[OK] OvergearPack.zip に変更はありません（SHA-256 一致・更新スキップ）" -ForegroundColor Green
    } else {
        Move-Item -Path $tempZip -Destination $outputZip -Force
        Write-Host "[OK] 統合リソースパックを更新しました: $outputZip ($((Get-Item $outputZip).Length) bytes)" -ForegroundColor Green
    }

    # 4. ローカルの Minecraft / OvergearLauncher resourcepacks へも自動コピー（ZIP のみ同期）
    $localTargets = @(
        (Join-Path $env:APPDATA ".minecraft\resourcepacks"),
        (Join-Path $env:APPDATA "OvergearFrontier\minecraft\resourcepacks"),
        (Join-Path $env:LOCALAPPDATA "OvergearFrontier\minecraft\resourcepacks")
    )
    foreach ($dir in $localTargets) {
        if (Test-Path $dir) {
            $destZip = Join-Path $dir "OvergearPack.zip"
            if ((Get-FileSha256 -Path $destZip) -ne $newHash) {
                Copy-Item -Path $outputZip -Destination $destZip -Force
                Write-Host "[OK] ローカルZIP配置: $destZip" -ForegroundColor Green
            }
        }
    }
}
finally {
    if (Test-Path $tempZip) {
        Remove-Item $tempZip -Force -ErrorAction SilentlyContinue
    }
    if (Test-Path $stagingDir) {
        Remove-Item $stagingDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}
