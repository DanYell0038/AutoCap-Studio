<#
.SYNOPSIS
    Packages the complete Windows Release build of AutoCap Studio into a
    self-contained ZIP archive alongside a SHA256SUMS.txt manifest.

.DESCRIPTION
    Verifies that build/windows/x64/runner/Release/ contains autocap_studio.exe,
    the data/ directory, and bundled DLLs so end users never hit missing-DLL
    errors, compresses the full directory contents into dist/, and writes
    dist/SHA256SUMS.txt in standard sha256sum format.

.EXAMPLE
    .\scripts\package_windows_release.ps1
    .\scripts\package_windows_release.ps1 -Version "0.1.0"
#>
[CmdletBinding()]
param(
    [string]$ReleaseDir = "build\windows\x64\runner\Release",
    [string]$OutputDir = "dist",
    [string]$Version = ""
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$repoRoot = Resolve-Path (Join-Path $PSScriptRoot "..")
$resolvedReleaseDir = if ([System.IO.Path]::IsPathRooted($ReleaseDir)) {
    $ReleaseDir
} else {
    Join-Path $repoRoot $ReleaseDir
}
$resolvedOutputDir = if ([System.IO.Path]::IsPathRooted($OutputDir)) {
    $OutputDir
} else {
    Join-Path $repoRoot $OutputDir
}

if (-not (Test-Path -LiteralPath $resolvedReleaseDir -PathType Container)) {
    throw "Release directory not found: $resolvedReleaseDir. Run 'flutter build windows --release' first."
}

$exePath = Join-Path $resolvedReleaseDir "autocap_studio.exe"
$dataDir = Join-Path $resolvedReleaseDir "data"
$dllFiles = @(Get-ChildItem -LiteralPath $resolvedReleaseDir -Filter "*.dll" -File)

if (-not (Test-Path -LiteralPath $exePath -PathType Leaf)) {
    throw "Missing executable: $exePath"
}
if (-not (Test-Path -LiteralPath $dataDir -PathType Container)) {
    throw "Missing Flutter data directory: $dataDir"
}
if ($dllFiles.Count -eq 0) {
    throw "No .dll runtime libraries found in $resolvedReleaseDir. Incomplete release build."
}

if (-not (Test-Path -LiteralPath $resolvedOutputDir -PathType Container)) {
    New-Item -ItemType Directory -Path $resolvedOutputDir -Force | Out-Null
}

$suffix = if ([string]::IsNullOrWhiteSpace($Version)) { "" } else { "-v$Version" }
$zipName = "AutoCapStudio-Windows-x64$suffix.zip"
$zipPath = Join-Path $resolvedOutputDir $zipName
$sumsPath = Join-Path $resolvedOutputDir "SHA256SUMS.txt"

if (Test-Path -LiteralPath $zipPath) {
    Remove-Item -LiteralPath $zipPath -Force
}

Write-Host "Packaging $resolvedReleaseDir ($($dllFiles.Count) DLLs + data/ + autocap_studio.exe)..."
Compress-Archive -Path (Join-Path $resolvedReleaseDir "*") -DestinationPath $zipPath -CompressionLevel Optimal

$zipHash = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash.ToLowerInvariant()
$exeHash = (Get-FileHash -LiteralPath $exePath -Algorithm SHA256).Hash.ToLowerInvariant()

$lines = @(
    "$zipHash  $zipName",
    "$exeHash  autocap_studio.exe"
)
Set-Content -LiteralPath $sumsPath -Value $lines -Encoding ASCII

$sizeMb = [Math]::Round((Get-Item -LiteralPath $zipPath).Length / 1MB, 2)
Write-Host "Created: $zipPath ($sizeMb MB)"
Write-Host "SHA-256: $zipHash"
Write-Host "Manifest: $sumsPath"
