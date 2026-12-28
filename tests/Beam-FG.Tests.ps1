BeforeAll {
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'

    $script:RepoRoot = Split-Path -Parent $PSScriptRoot
    $script:ManagerRoot = Join-Path $script:RepoRoot 'manager'
    $script:CoreModulePath = Join-Path $script:ManagerRoot 'Beam-FG.Core.psm1'
    $script:UpdateModulePath = Join-Path $script:ManagerRoot 'Beam-FG.Update.psm1'
    $script:DiagnosticsModulePath = Join-Path $script:ManagerRoot 'Beam-FG.Diagnostics.psm1'
    $script:UiModulePath = Join-Path $script:ManagerRoot 'Beam-FG.Ui.psm1'

    Import-Module $script:CoreModulePath -Force -DisableNameChecking
    Import-Module $script:UpdateModulePath -Force
    Import-Module $script:DiagnosticsModulePath -Force
    Import-Module $script:UiModulePath -Force

    function New-MockBeamNGEnvironment {
        param([string]$Root)

        $Root = [System.IO.Path]::GetFullPath($Root)
        $gameRoot = Join-Path $Root 'Game'
    $userRoot = Join-Path $Root 'User'
    $launcherIni = Join-Path $Root 'BeamNG.drive.ini'

    New-Item -ItemType Directory -Path (Join-Path $gameRoot 'Bin64') -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $gameRoot 'ui\ui-vue\src\modules\options\runtime') -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $gameRoot 'shaders\common\postFx\hdr') -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $userRoot 'settings\cloud') -Force | Out-Null
    New-Item -ItemType Directory -Path (Join-Path $userRoot 'temp\shaders') -Force | Out-Null

    [System.IO.File]::WriteAllBytes((Join-Path $gameRoot 'Bin64\BeamNG.drive.x64.exe'), [byte[]](0x4D, 0x5A, 0x90, 0x00))

    $layoutJson = @'
{
  "items": [
    {
      "categoryId": "graphics",
      "items": [
        {
          "items": [
            { "setting": "GraphicAntialiasType", "label": "Anti-Aliasing" },
            { "setting": "GraphicUpscalingSharpness", "label": "Sharpness" }
          ]
        }
      ]
    }
  ]
}
'@
    [System.IO.File]::WriteAllText((Join-Path $gameRoot 'ui\ui-vue\src\modules\options\runtime\layout.json'), $layoutJson, [System.Text.UTF8Encoding]::new($false))

    $conditionsJs = @"
export default {
  methods: {
    GraphicAntialiasEnabled(values) {
      return values.GraphicAntialiasType !== "off"
    },
  }
}
"@
    [System.IO.File]::WriteAllText((Join-Path $gameRoot 'ui\ui-vue\src\modules\options\runtime\conditions.js'), $conditionsJs, [System.Text.UTF8Encoding]::new($false))

    $hdrHlsl = @'
static const uint OutputMode_scRGB = 1;
static const uint OutputMode_HDR10 = 2;
float4 encodeHdr(uint outputMode, float4 color) {
  if (outputMode == OutputMode_HDR10) { return color; }
  return color;
}
'@
    [System.IO.File]::WriteAllText((Join-Path $gameRoot 'shaders\common\postFx\hdr\hdrEncode.h.hlsl'), $hdrHlsl, [System.Text.UTF8Encoding]::new($false))

    $settingsJson = '{ "GraphicAntialiasType": "dlss", "GraphicUpscalingQuality": "quality" }'
    [System.IO.File]::WriteAllText((Join-Path $userRoot 'settings\settings.json'), $settingsJson, [System.Text.UTF8Encoding]::new($false))
    [System.IO.File]::WriteAllText((Join-Path $userRoot 'settings\cloud\settings.json'), '{ "userLanguage": "en-US" }', [System.Text.UTF8Encoding]::new($false))
    [System.IO.File]::WriteAllText((Join-Path $userRoot 'temp\shaders\dummy.cache'), 'cache', [System.Text.UTF8Encoding]::new($false))
    [System.IO.File]::WriteAllText($launcherIni, "version = 0.41.0.0`r`nuserFolder = `"$userRoot`"`r`n", [System.Text.UTF8Encoding]::new($false))

        return [pscustomobject]@{
            Root = $Root
            GameRoot = $gameRoot
            UserRoot = $userRoot
            LauncherIni = $launcherIni
        }
    }
}

Describe 'PowerShell syntax validation' {
    It 'parses all .ps1 and .psm1 files without syntax errors' {
        $files = @(
            Get-ChildItem -LiteralPath (Join-Path $script:RepoRoot 'manager') -Recurse -Include '*.ps1', '*.psm1' -File
            Get-ChildItem -LiteralPath (Join-Path $script:RepoRoot 'scripts') -Recurse -Include '*.ps1', '*.psm1' -File
            Get-ChildItem -LiteralPath (Join-Path $script:RepoRoot 'tests') -Recurse -Include '*.ps1', '*.psm1' -File
        )
        $files.Count | Should -BeGreaterThan 0
        foreach ($file in $files) {
            $tokens = $null
            $errors = $null
            [void][System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$tokens, [ref]$errors)
            if (@($errors).Count -gt 0) {
                $messages = ($errors | ForEach-Object { "$($_.Extent.StartLineNumber): $($_.Message)" }) -join '; '
                throw "Syntax error in $($file.FullName): $messages"
            }
        }
    }
}

Describe 'Payload manifest and documentation consistency' {
    It 'matches VERSION and passes payload SHA-256 integrity checks' {
        $version = (Get-Content -LiteralPath (Join-Path $script:RepoRoot 'VERSION') -Raw).Trim()
        $manifest = InModuleScope -ModuleName 'Beam-FG.Core' {
            Assert-BeamFGPayloadIntegrity -PackageRoot (Get-BeamFGPackageRoot)
        }
        $manifest.packageVersion | Should -Be $version
    }

    It 'keeps THIRD_PARTY_NOTICES.md SHA-256 hashes synchronized with payload/manifest.json' {
        $manifest = Get-Content -LiteralPath (Join-Path $script:RepoRoot 'payload\manifest.json') -Raw | ConvertFrom-Json
        $notices = Get-Content -LiteralPath (Join-Path $script:RepoRoot 'THIRD_PARTY_NOTICES.md') -Raw
        $matches = [regex]::Matches($notices, '(?m)^\|\s*`([^`]+\.(?:dll|asi))`(?:\s*\|\s*`[^`]+`)?\s*\|\s*`([0-9a-f]{64})`\s*\|')
        $matches.Count | Should -BeGreaterThan 0
        foreach ($m in $matches) {
            $listedName = $m.Groups[1].Value.Replace('\', '/')
            $listedHash = $m.Groups[2].Value.ToLowerInvariant()
            $candidates = @($manifest.files | Where-Object {
                $_.path -ieq $listedName -or $_.path.EndsWith("/$listedName", [System.StringComparison]::OrdinalIgnoreCase)
            })
            $candidates.Count | Should -Be 1
            $candidates[0].sha256.ToLowerInvariant() | Should -Be $listedHash
        }
    }

    It 'lists identical renderer patches in build-native-release.ps1, source/renderer/README.md, and disk' {
        $rendererDir = Join-Path $script:RepoRoot 'source\renderer'
        $diskPatches = @(Get-ChildItem -LiteralPath $rendererDir -Filter '*.patch' -File | Select-Object -ExpandProperty Name | Sort-Object)
        $buildScript = Get-Content -LiteralPath (Join-Path $script:RepoRoot 'scripts\build-native-release.ps1') -Raw
        $scriptPatches = @([regex]::Matches($buildScript, "'([^']+\.patch)'") | ForEach-Object { $_.Groups[1].Value } | Sort-Object)
        $readme = Get-Content -LiteralPath (Join-Path $rendererDir 'README.md') -Raw
        $readmeBullets = @([regex]::Matches($readme, '(?m)^-\s*`([^`]+\.patch)`') | ForEach-Object { $_.Groups[1].Value } | Sort-Object)
        $readmeApply = @([regex]::Matches($readme, 'apply\s+\.\.\\([^\s`]+\.patch)') | ForEach-Object { $_.Groups[1].Value } | Sort-Object)

        ($scriptPatches -join ',') | Should -Be ($diskPatches -join ',')
        ($readmeBullets -join ',') | Should -Be ($diskPatches -join ',')
        ($readmeApply -join ',') | Should -Be ($diskPatches -join ',')
    }
}

Describe 'Version parsing, comparison, and release selection' {
    It 'compares semantic versions including leading-zero minor versions and prereleases' {
        (Compare-BeamFGVersion -Left 'v1.11' -Right '1.11') | Should -Be 0
        (Compare-BeamFGVersion -Left '1.11' -Right '1.10') | Should -Be 1
        (Compare-BeamFGVersion -Left '1.09' -Right '1.9') | Should -Be -1
        (Compare-BeamFGVersion -Left '1.12-alpha.1' -Right '1.12') | Should -Be -1
        (Compare-BeamFGVersion -Left '1.12-alpha.2' -Right '1.12-alpha.10') | Should -Be -1
    }

    It 'throws on invalid version strings' {
        { ConvertTo-BeamFGVersion -Version 'not-a-version' } | Should -Throw
    }

    It 'ignores drafts and prereleases by default and selects the newest stable release' {
        $releases = @(
            [pscustomobject]@{
                tag_name = 'v1.99'; draft = $true; prerelease = $false; html_url = 'https://example/draft'; name = 'Draft'; body = ''; assets = @()
            },
            [pscustomobject]@{
                tag_name = 'v1.20-beta.1'; draft = $false; prerelease = $true; html_url = 'https://example/pre'; name = 'Pre'; body = ''; assets = @()
            },
            [pscustomobject]@{
                tag_name = 'v1.12'; draft = $false; prerelease = $false; html_url = 'https://example/1.12'; name = 'v1.12'; body = '';
                assets = @(
                    [pscustomobject]@{ name = 'Beam-FG-v1.12.zip'; browser_download_url = 'https://example/1.12.zip'; digest = $null },
                    [pscustomobject]@{ name = 'Beam-FG-v1.12.zip.sha256'; browser_download_url = 'https://example/1.12.sha256' }
                )
            }
        )
        $result = Select-BeamFGRelease -CurrentVersion '1.11' -Releases $releases -IncludePrerelease $false
        $result.UpdateAvailable | Should -Be $true
        $result.LatestVersion | Should -Be '1.12'
    }

    It 'throws when the newest available release is missing required assets' {
        $releases = @(
            [pscustomobject]@{
                tag_name = 'v1.12'; draft = $false; prerelease = $false; html_url = 'https://example/1.12'; name = 'v1.12'; body = '';
                assets = @(
                    [pscustomobject]@{ name = 'Beam-FG-v1.12.zip'; browser_download_url = 'https://example/1.12.zip'; digest = $null }
                )
            }
        )
        { Select-BeamFGRelease -CurrentVersion '1.11' -Releases $releases -IncludePrerelease $false } | Should -Throw
    }
}

Describe 'GPU profile resolution' {
    It 'maps compute capabilities and adapter names correctly' {
        InModuleScope -ModuleName 'Beam-FG.Core' {
            (Resolve-NvidiaRtxAdapterProfile -Name 'NVIDIA GeForce RTX 2080 Ti' -ComputeCapability '7.5').Profile | Should -Be 'LegacyRTX'
            (Resolve-NvidiaRtxAdapterProfile -Name 'NVIDIA GeForce RTX 3080' -ComputeCapability '8.6').Profile | Should -Be 'LegacyRTX'
            (Resolve-NvidiaRtxAdapterProfile -Name 'NVIDIA GeForce RTX 4090' -ComputeCapability '8.9').Profile | Should -Be 'NativeRTX'
            (Resolve-NvidiaRtxAdapterProfile -Name 'NVIDIA GeForce RTX 5090' -ComputeCapability '12.0').Profile | Should -Be 'NativeRTX'
            (Resolve-NvidiaRtxAdapterProfile -Name 'NVIDIA GeForce RTX 4070' -ComputeCapability '').Profile | Should -Be 'NativeRTX'
            (Resolve-NvidiaRtxAdapterProfile -Name 'NVIDIA GeForce RTX 3060' -ComputeCapability '').Profile | Should -Be 'LegacyRTX'
            (Resolve-NvidiaRtxAdapterProfile -Name 'AMD Radeon RX 7900 XTX' -ComputeCapability '') | Should -BeNullOrEmpty
        }
    }

    It 'throws when mixed RTX generations are detected' {
        InModuleScope -ModuleName 'Beam-FG.Core' {
            $adapters = @(
                [pscustomobject]@{ Name = 'NVIDIA GeForce RTX 3080'; ComputeCapability = '8.6' },
                [pscustomobject]@{ Name = 'NVIDIA GeForce RTX 4090'; ComputeCapability = '8.9' }
            )
            { Select-NvidiaRtxProfile -Adapters $adapters } | Should -Throw
        }
    }
}

Describe 'Isolated mock BeamNG install, recovery, reinstall, uninstall, and conflict handling' {
    BeforeAll {
        Mock Assert-BeamNGClosed -ModuleName 'Beam-FG.Core' {}
    }

    It "installs, verifies, recovers state, reinstalls, and cleanly uninstalls profile <_>" -ForEach @('Universal', 'NativeRTX', 'LegacyRTX') {
        $profileName = $_
        $tempRoot = Join-Path $env:TEMP ('BeamFG-Test-' + [Guid]::NewGuid().ToString('N'))
        try {
            $mock = New-MockBeamNGEnvironment -Root $tempRoot
            $state = Install-BeamFG -GameRoot $mock.GameRoot -LauncherIni $mock.LauncherIni -Profile $profileName -SkipRestorePoint
            $state.profile | Should -Be $profileName

            $layoutText = [System.IO.File]::ReadAllText((Join-Path $mock.UserRoot 'ui\ui-vue\src\modules\options\runtime\layout.json'))
            $layoutText | Should -Match '\(2\u00D7\)'
            $layoutText | Should -Match 'BeamNGFramePacerEnabled'
            $layoutText | Should -Match 'BeamNGFramePacerTargetFps'
            $layoutText | Should -Match 'BngSlider'
            $layoutText | Should -Match '"min":\s*20'
            $layoutText | Should -Match '"max":\s*240'
            (Test-Path -LiteralPath (Join-Path $mock.UserRoot 'shaders\common\postFx\hdr\hdrEncode.h.hlsl')) | Should -Be $true
            (Test-Path -LiteralPath (Join-Path $mock.UserRoot 'mods\unpacked\Beam-FG\lua\ge\extensions\beamFGLifecycle.lua')) | Should -Be $true

            $status = Get-BeamFGStatus -GameRoot $mock.GameRoot -LauncherIni $mock.LauncherIni
            $status.installed | Should -Be $true
            $status.healthy | Should -Be $true
            (Test-Path -LiteralPath $status.statePath -PathType Leaf) | Should -Be $true

            # Sync native diagnostic logging keeps status healthy
            Sync-BeamFGNativeDiagnosticLogging -GameRoot $mock.GameRoot -UserRoot $mock.UserRoot | Out-Null
            (Get-BeamFGStatus -GameRoot $mock.GameRoot -LauncherIni $mock.LauncherIni).healthy | Should -Be $true

            # Delete primary state and verify backup recovery returns an existing statePath
            Remove-Item -LiteralPath $status.primaryStatePath -Force
            $recovered = Get-BeamFGStatus -GameRoot $mock.GameRoot -LauncherIni $mock.LauncherIni
            $recovered.installed | Should -Be $true
            $recovered.stateRecoveredFromBackup | Should -Be $true
            (Test-Path -LiteralPath $recovered.statePath -PathType Leaf) | Should -Be $true

            # Persist user settings and verify Reinstall preserves them
            $settingsPath = Join-Path $mock.UserRoot 'settings\settings.json'
            $settingsJson = '{ "GraphicAntialiasType": "dlss", "GraphicUpscalingQuality": "quality", "BeamNGFrameGenerationEnabled": true, "BeamNGFrameGenerationMultiplier": 3, "BeamNGFramePacerEnabled": true, "BeamNGFramePacerTargetFps": 80 }'
            [System.IO.File]::WriteAllText($settingsPath, $settingsJson, [System.Text.UTF8Encoding]::new($false))

            $reinstalled = Reinstall-BeamFG -GameRoot $mock.GameRoot -LauncherIni $mock.LauncherIni
            $reinstalled.profile | Should -Be $profileName
            $postSettings = Get-Content -LiteralPath $settingsPath -Raw | ConvertFrom-Json
            [bool]$postSettings.BeamNGFrameGenerationEnabled | Should -Be $true
            [int]$postSettings.BeamNGFrameGenerationMultiplier | Should -Be 3
            [bool]$postSettings.BeamNGFramePacerEnabled | Should -Be $true
            [int]$postSettings.BeamNGFramePacerTargetFps | Should -Be 80

            # Uninstall cleanly removes overrides, settings keys, and residue
            $uninstall = Uninstall-BeamFG -GameRoot $mock.GameRoot -LauncherIni $mock.LauncherIni -SkipRestorePoint
            $uninstall.restored | Should -Be $true
            (Test-Path -LiteralPath (Join-Path $mock.GameRoot 'Bin64\dxgi.dll')) | Should -Be $false
            (Test-Path -LiteralPath (Join-Path $mock.UserRoot 'ui\ui-vue\src\modules\options\runtime\layout.json')) | Should -Be $false
            (Test-Path -LiteralPath (Join-Path $mock.UserRoot 'ui\ui-vue\src\modules\options\runtime\conditions.js')) | Should -Be $false
            (Test-Path -LiteralPath (Join-Path $mock.UserRoot 'shaders\common\postFx\hdr\hdrEncode.h.hlsl')) | Should -Be $false
            $finalSettings = Get-Content -LiteralPath $settingsPath -Raw | ConvertFrom-Json
            ($finalSettings.PSObject.Properties.Name -contains 'BeamNGFrameGenerationEnabled') | Should -Be $false
            ($finalSettings.PSObject.Properties.Name -contains 'BeamNGFrameGenerationMultiplier') | Should -Be $false
            ($finalSettings.PSObject.Properties.Name -contains 'BeamNGFramePacerEnabled') | Should -Be $false
            ($finalSettings.PSObject.Properties.Name -contains 'BeamNGFramePacerTargetFps') | Should -Be $false

            $finalStatus = Get-BeamFGStatus -GameRoot $mock.GameRoot -LauncherIni $mock.LauncherIni
            $finalStatus.installed | Should -Be $false
            $finalStatus.hasResidue | Should -Be $false
        } finally {
            if (Test-Path -LiteralPath $tempRoot) { Remove-Item -LiteralPath $tempRoot -Recurse -Force }
        }
    }

    It 'rejects installation when a conflicting third-party dxgi.dll exists' {
        $tempRoot = Join-Path $env:TEMP ('BeamFG-Conflict-' + [Guid]::NewGuid().ToString('N'))
        try {
            $mock = New-MockBeamNGEnvironment -Root $tempRoot
            [System.IO.File]::WriteAllText((Join-Path $mock.GameRoot 'Bin64\dxgi.dll'), 'third-party-proxy')
            { Install-BeamFG -GameRoot $mock.GameRoot -LauncherIni $mock.LauncherIni -Profile 'Universal' -SkipRestorePoint } | Should -Throw '*conflicting*'
        } finally {
            if (Test-Path -LiteralPath $tempRoot) { Remove-Item -LiteralPath $tempRoot -Recurse -Force }
        }
    }

    It 'detects and cleanly uninstalls legacy FrameGenNG install-state.json' {
        $tempRoot = Join-Path $env:TEMP ('BeamFG-Legacy-' + [Guid]::NewGuid().ToString('N'))
        try {
            $mock = New-MockBeamNGEnvironment -Root $tempRoot
            $legacyData = Join-Path $mock.UserRoot 'FrameGenNG'
            $legacyBackup = Join-Path $legacyData 'backups\old-backup'
            New-Item -ItemType Directory -Path $legacyBackup -Force | Out-Null
            $dummyTarget = Join-Path $mock.GameRoot 'Bin64\FrameGenNG.ini'
            [System.IO.File]::WriteAllText($dummyTarget, "; FrameGenNG production configuration for BeamNG.drive.`r`n", [System.Text.UTF8Encoding]::new($false))
            $dummyHash = (Get-FileHash -LiteralPath $dummyTarget -Algorithm SHA256).Hash.ToLowerInvariant()
            $legacyState = [pscustomobject][ordered]@{
                schemaVersion = 3
                product = 'FrameGenNG'
                version = '1.05'
                gameRoot = $mock.GameRoot
                userRoot = $mock.UserRoot
                profile = 'Universal'
                backupRoot = $legacyBackup
                settingsPath = Join-Path $mock.UserRoot 'settings\settings.json'
                settings = @()
                targets = @(
                    [pscustomobject][ordered]@{
                        destination = $dummyTarget
                        existed = $false
                        backupName = 'target-000'
                        isDirectory = $false
                        originalSha256 = $null
                        installedSha256 = $dummyHash
                    }
                )
            }
            $legacyStatePath = Join-Path $legacyData 'install-state.json'
            [System.IO.File]::WriteAllText($legacyStatePath, ($legacyState | ConvertTo-Json -Depth 10), [System.Text.UTF8Encoding]::new($false))

            $status = Get-BeamFGStatus -GameRoot $mock.GameRoot -LauncherIni $mock.LauncherIni
            $status.installed | Should -Be $true
            $status.statePath | Should -Be $legacyStatePath

            $res = Uninstall-BeamFG -GameRoot $mock.GameRoot -LauncherIni $mock.LauncherIni -SkipRestorePoint
            $res.restored | Should -Be $true
            (Test-Path -LiteralPath $dummyTarget) | Should -Be $false
            (Test-Path -LiteralPath $legacyStatePath) | Should -Be $false
        } finally {
            if (Test-Path -LiteralPath $tempRoot) { Remove-Item -LiteralPath $tempRoot -Recurse -Force }
        }
    }
}

Describe 'Restore points, diagnostics, and update archive validation' {
    BeforeAll {
        Mock Assert-BeamNGClosed -ModuleName 'Beam-FG.Core' {}
    }

    It 'creates, lists (skipping corrupt metadata), and deletes restore points' {
        $tempRoot = Join-Path $env:TEMP ('BeamFG-RP-' + [Guid]::NewGuid().ToString('N'))
        try {
            $mock = New-MockBeamNGEnvironment -Root $tempRoot
            $created = New-BeamFGRestorePoint -UserRoot $mock.UserRoot -Reason 'manual' -Label 'Test Point' -GameRoot $mock.GameRoot -LauncherIni $mock.LauncherIni
            $created | Should -Not -BeNullOrEmpty

            # Inject a corrupt restore point with malformed createdAt
            $badDir = Join-Path $mock.UserRoot 'Beam-FG\restore-points\corrupt-point'
            New-Item -ItemType Directory -Path $badDir -Force | Out-Null
            [System.IO.File]::WriteAllText((Join-Path $badDir 'package.zip'), 'not-a-zip')
            [System.IO.File]::WriteAllText((Join-Path $badDir 'metadata.json'), '{ "schemaVersion": 1, "createdAt": "NOT_A_DATE" }')

            $points = @(Get-BeamFGRestorePoints -UserRoot $mock.UserRoot)
            $points.Count | Should -Be 1
            $points[0].id | Should -Be $created.id

            Remove-BeamFGRestorePoint -UserRoot $mock.UserRoot -Id $created.id
            @(Get-BeamFGRestorePoints -UserRoot $mock.UserRoot).Count | Should -Be 0
        } finally {
            if (Test-Path -LiteralPath $tempRoot) { Remove-Item -LiteralPath $tempRoot -Recurse -Force }
        }
    }

    It 'sanitizes user profile paths, reports environment warnings, and exports a sanitized diagnostic bundle' {
        $raw = 'Path=C:\Users\Alice\AppData\Local\BeamNG Json="C:\\Users\\Alice\\Documents\\test.log" Posix=C:/Users/Alice/foo'
        $sanitized = Protect-BeamFGDiagnosticText -Text $raw -UserProfilePath 'C:\Users\Alice' -UserName 'Alice'
        $sanitized | Should -Not -Match 'Alice'
        $sanitized | Should -Match '%USERPROFILE%'

        $tempRoot = Join-Path $env:TEMP ('BeamFG-Diag-' + [Guid]::NewGuid().ToString('N'))
        try {
            $mock = New-MockBeamNGEnvironment -Root $tempRoot
            [System.IO.File]::WriteAllText((Join-Path $mock.GameRoot 'Bin64\ReShade.ini'), '')
            $envInfo = Get-BeamFGEnvironmentDiagnostics -GameRoot $mock.GameRoot
            ($envInfo.thirdPartyIndicators -join ',') | Should -Match 'ReShade\.ini'

            $fakeEnv = [pscustomobject]@{
                osBuild = 18362
                osBuildSupported = $false
                hagsStatus = 'Disabled'
                beamNGRunning = $true
                gpus = @()
                thirdPartyIndicators = @('ReShade.ini')
            }
            $fakeStatus = [pscustomobject]@{ installed = $false; hasResidue = $true; version = '1.11'; gameRoot = $mock.GameRoot }
            $summary = Get-BeamFGDiagnosticSummary -Status $fakeStatus -Environment $fakeEnv
            $summary.warnings.Count | Should -Be 5

            $logPath = Join-Path $mock.UserRoot 'beamng.log'
            [System.IO.File]::WriteAllText($logPath, "loaded $($env:USERPROFILE)\test.json`r`n", [System.Text.UTF8Encoding]::new($false))
            $bundle = Export-BeamFGDiagnosticBundle -PackageRoot $script:RepoRoot -GameRoot $mock.GameRoot -UserRoot $mock.UserRoot -Status $fakeStatus
            (Test-Path -LiteralPath $bundle.path -PathType Leaf) | Should -Be $true

            Add-Type -AssemblyName System.IO.Compression.FileSystem
            $zip = [System.IO.Compression.ZipFile]::OpenRead($bundle.path)
            try {
                $reportEntry = $zip.GetEntry('report.json')
                if ($null -eq $reportEntry) { $reportEntry = @($zip.Entries | Where-Object { $_.FullName -like '*report.json' })[0] }
                $reader = New-Object System.IO.StreamReader($reportEntry.Open())
                try { $reportText = $reader.ReadToEnd() } finally { $reader.Dispose() }
                $reportObj = $reportText | ConvertFrom-Json
                [bool]$reportObj.pathsSanitized | Should -Be $true
                if (-not [string]::IsNullOrWhiteSpace($env:USERPROFILE)) {
                    $reportText.ToLowerInvariant().Contains($env:USERPROFILE.ToLowerInvariant()) | Should -Be $false
                }
            } finally {
                $zip.Dispose()
            }
        } finally {
            if (Test-Path -LiteralPath $tempRoot) { Remove-Item -LiteralPath $tempRoot -Recurse -Force }
        }
    }

    It 'validates legitimate update archives and rejects tampered, missing-file, or traversal archives' {
        $tempRoot = Join-Path $env:TEMP ('BeamFG-Zip-' + [Guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $tempRoot -Force | Out-Null
        Add-Type -AssemblyName System.IO.Compression
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        try {
            $required = @(
                'Beam-FG/VERSION',
                'Beam-FG/Beam-FG Manager.vbs',
                'Beam-FG/manager/Beam-FG-Manager.ps1',
                'Beam-FG/manager/Beam-FG.Core.psm1',
                'Beam-FG/manager/Core/Beam-FG.Json.ps1',
                'Beam-FG/manager/Core/Beam-FG.Recovery.ps1',
                'Beam-FG/manager/Beam-FG.Update.psm1',
                'Beam-FG/manager/Beam-FG.Diagnostics.psm1',
                'Beam-FG/manager/Beam-FG.Ui.psm1',
                'Beam-FG/manager/Beam-FG-Updater.ps1',
                'Beam-FG/payload/manifest.json'
            )

            function Write-TestZip {
                param([string]$ZipPath, [string[]]$Entries)
                if (Test-Path -LiteralPath $ZipPath) { Remove-Item -LiteralPath $ZipPath -Force }
                $z = [System.IO.Compression.ZipFile]::Open($ZipPath, [System.IO.Compression.ZipArchiveMode]::Create)
                try {
                    foreach ($e in $Entries) {
                        $entry = $z.CreateEntry($e)
                        $sw = New-Object System.IO.StreamWriter($entry.Open())
                        try { $sw.Write('ok') } finally { $sw.Dispose() }
                    }
                } finally { $z.Dispose() }
                $hash = (Get-FileHash -LiteralPath $ZipPath -Algorithm SHA256).Hash.ToLowerInvariant()
                $shaPath = "$ZipPath.sha256"
                [System.IO.File]::WriteAllText($shaPath, "$hash  $(Split-Path -Leaf $ZipPath)`n")
                return $shaPath
            }

            $validZip = Join-Path $tempRoot 'valid.zip'
            $validSha = Write-TestZip -ZipPath $validZip -Entries $required
            (Assert-BeamFGUpdateArchive -ZipPath $validZip -ChecksumPath $validSha -ExpectedVersion '1.11').Version | Should -Be '1.11'

            # Tampered checksum
            $badSha = Join-Path $tempRoot 'bad.sha256'
            [System.IO.File]::WriteAllText($badSha, ('0' * 64) + "  valid.zip`n")
            { Assert-BeamFGUpdateArchive -ZipPath $validZip -ChecksumPath $badSha -ExpectedVersion '1.11' } | Should -Throw

            # Missing required file (Beam-FG-Manager.ps1)
            $missingZip = Join-Path $tempRoot 'missing.zip'
            $missingEntries = @($required | Where-Object { $_ -ne 'Beam-FG/manager/Beam-FG-Manager.ps1' })
            $missingSha = Write-TestZip -ZipPath $missingZip -Entries $missingEntries
            { Assert-BeamFGUpdateArchive -ZipPath $missingZip -ChecksumPath $missingSha -ExpectedVersion '1.11' } | Should -Throw

            # Path traversal entry
            $travZip = Join-Path $tempRoot 'traversal.zip'
            $travEntries = $required + @('Beam-FG/../evil.txt')
            $travSha = Write-TestZip -ZipPath $travZip -Entries $travEntries
            { Assert-BeamFGUpdateArchive -ZipPath $travZip -ChecksumPath $travSha -ExpectedVersion '1.11' } | Should -Throw
        } finally {
            if (Test-Path -LiteralPath $tempRoot) { Remove-Item -LiteralPath $tempRoot -Recurse -Force }
        }
    }
}
