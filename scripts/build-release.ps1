[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$version = (Get-Content -LiteralPath (Join-Path $repoRoot 'VERSION') -Raw).Trim()
& (Join-Path $PSScriptRoot 'Update-PayloadManifest.ps1') | Out-Null
$distRoot = Join-Path $repoRoot 'dist'
$stageRoot = Join-Path $distRoot "Beam-FG-v$version"
$packageRoot = Join-Path $stageRoot 'Beam-FG'
$zipPath = Join-Path $distRoot "Beam-FG-v$version.zip"

if (Test-Path -LiteralPath $stageRoot) { Remove-Item -LiteralPath $stageRoot -Recurse -Force }
if (Test-Path -LiteralPath $zipPath) { Remove-Item -LiteralPath $zipPath -Force }
New-Item -ItemType Directory -Path $packageRoot -Force | Out-Null

$releaseEntries = @(
    '.gitignore', 'VERSION', 'README.md', 'LICENSE', 'NOTICE', 'THIRD_PARTY_NOTICES.md',
    'Beam-FG Manager.vbs', 'Install Beam-FG.cmd',
    'Reinstall Beam-FG after BeamNG update.cmd', 'Uninstall Beam-FG.cmd',
    'manager', 'payload', 'docs', 'licenses', 'source'
)
foreach ($entry in $releaseEntries) {
    Copy-Item -LiteralPath (Join-Path $repoRoot $entry) -Destination $packageRoot -Recurse -Force
}

Compress-Archive -LiteralPath $packageRoot -DestinationPath $zipPath -CompressionLevel Optimal
Add-Type -AssemblyName System.IO.Compression.FileSystem
$zip = [System.IO.Compression.ZipFile]::OpenRead($zipPath)
try {
    $invalid = @($zip.Entries | Where-Object {
        $normalizedName = $_.FullName.Replace('\', '/')
        -not $normalizedName.StartsWith('Beam-FG/', [System.StringComparison]::OrdinalIgnoreCase)
    })
    if ($invalid.Count -gt 0) { throw 'The ZIP contains files outside the Beam-FG folder.' }
} finally {
    $zip.Dispose()
}

$hash = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash.ToLowerInvariant()
[System.IO.File]::WriteAllText("$zipPath.sha256", "$hash  $(Split-Path -Leaf $zipPath)`n", [System.Text.UTF8Encoding]::new($false))
[pscustomobject]@{ zip = $zipPath; sha256 = $hash; size = (Get-Item -LiteralPath $zipPath).Length }

