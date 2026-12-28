Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

. (Join-Path $PSScriptRoot 'Core\Beam-FG.Json.ps1')

$script:SettingsFileName = 'manager-settings.json'
$script:DiagnosticLogLimit = 7
$script:DiagnosticLogSizeLimit = 2MB
$script:DiagnosticExportLimit = 5
$script:DiagnosticNativeLogLimit = 5
$script:DiagnosticTransactionLogLimit = 5
$script:DiagnosticCrashDumpLimit = 5
$script:DiagnosticTextTailLines = 12000

function Get-BeamFGDiagnosticRoot {
    param([Parameter(Mandatory)][string]$UserRoot)
    return Join-Path $UserRoot 'Beam-FG\diagnostics'
}

function Get-BeamFGManagerSettings {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$UserRoot)
    $path = Join-Path (Join-Path $UserRoot 'Beam-FG') $script:SettingsFileName
    if (Test-Path -LiteralPath $path -PathType Leaf) {
        try {
            $value = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
            return [pscustomobject][ordered]@{
                schemaVersion = 1
                advancedDiagnostics = [bool]$value.advancedDiagnostics
            }
        } catch {
            # A damaged preference file falls back to the safe, disabled state.
        }
    }
    return [pscustomobject][ordered]@{ schemaVersion = 1; advancedDiagnostics = $false }
}

function Set-BeamFGAdvancedDiagnostics {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$UserRoot, [Parameter(Mandatory)][bool]$Enabled)
    $path = Join-Path (Join-Path $UserRoot 'Beam-FG') $script:SettingsFileName
    New-Item -ItemType Directory -Path (Split-Path -Parent $path) -Force | Out-Null
    $value = [pscustomobject][ordered]@{ schemaVersion = 1; advancedDiagnostics = $Enabled }
    [System.IO.File]::WriteAllText($path, ($value | ConvertTo-Json -Depth 5), [System.Text.UTF8Encoding]::new($false))
    return $value
}

function Set-BeamFGNativeDiagnosticLogging {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$GameRoot,
        [Parameter(Mandatory)][bool]$Enabled
    )

    $configPath = Join-Path $GameRoot 'Bin64\Beam-FG.ini'
    if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) { return $false }

    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.AddRange([string[]](Get-Content -LiteralPath $configPath))
    $logSectionIndex = -1
    $nextSectionIndex = $lines.Count
    for ($index = 0; $index -lt $lines.Count; $index++) {
        if ($lines[$index].Trim() -ieq '[Log]') {
            $logSectionIndex = $index
            continue
        }
        if ($logSectionIndex -ge 0 -and $index -gt $logSectionIndex -and $lines[$index].Trim() -match '^\[.+\]$') {
            $nextSectionIndex = $index
            break
        }
    }
    if ($logSectionIndex -lt 0) { throw "The [Log] section is missing from $configPath" }

    $settings = [ordered]@{
        LogToFile = if ($Enabled) { 'true' } else { 'false' }
        LogLevel = if ($Enabled) { '1' } else { '2' }
    }
    foreach ($setting in $settings.GetEnumerator()) {
        $settingIndex = -1
        for ($index = $logSectionIndex + 1; $index -lt $nextSectionIndex; $index++) {
            if ($lines[$index] -match ('^\s*{0}\s*=' -f [regex]::Escape($setting.Key))) {
                $settingIndex = $index
                break
            }
        }
        if ($settingIndex -ge 0) {
            $lines[$settingIndex] = "$($setting.Key)=$($setting.Value)"
        } else {
            $lines.Insert($nextSectionIndex, "$($setting.Key)=$($setting.Value)")
            $nextSectionIndex++
        }
    }
    [System.IO.File]::WriteAllLines($configPath, $lines, [System.Text.UTF8Encoding]::new($false))
    return $true
}

function Write-BeamFGDiagnosticLog {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$UserRoot,
        [Parameter(Mandatory)][string]$Message,
        [ValidateSet('Info','Warning','Error')][string]$Level = 'Info',
        [switch]$Force
    )
    $settings = Get-BeamFGManagerSettings -UserRoot $UserRoot
    if (-not $Force -and -not [bool]$settings.advancedDiagnostics) { return $null }

    $logsRoot = Join-Path (Get-BeamFGDiagnosticRoot -UserRoot $UserRoot) 'manager-logs'
    New-Item -ItemType Directory -Path $logsRoot -Force | Out-Null
    $path = Join-Path $logsRoot ("manager-{0}.log" -f (Get-Date -Format 'yyyyMMdd'))
    if ((Test-Path -LiteralPath $path -PathType Leaf) -and (Get-Item -LiteralPath $path).Length -ge $script:DiagnosticLogSizeLimit) {
        $path = Join-Path $logsRoot ("manager-{0}.log" -f (Get-Date -Format 'yyyyMMdd-HHmmss'))
    }
    $line = "{0} [{1}] {2}`r`n" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss.fff'), $Level.ToUpperInvariant(), $Message
    [System.IO.File]::AppendAllText($path, $line, [System.Text.UTF8Encoding]::new($false))
    foreach ($old in @(Get-ChildItem -LiteralPath $logsRoot -Filter 'manager-*.log' -File -Force | Sort-Object LastWriteTime -Descending | Select-Object -Skip $script:DiagnosticLogLimit)) {
        Remove-Item -LiteralPath $old.FullName -Force
    }
    return $path
}

function Sync-BeamFGNativeDiagnosticLogging {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$GameRoot,
        [Parameter(Mandatory)][string]$UserRoot
    )

    $settings = Get-BeamFGManagerSettings -UserRoot $UserRoot
    return Set-BeamFGNativeDiagnosticLogging -GameRoot $GameRoot -Enabled ([bool]$settings.advancedDiagnostics)
}

function Protect-BeamFGDiagnosticText {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][AllowEmptyString()][string]$Text,
        [string]$UserProfilePath = $env:USERPROFILE,
        [string]$UserName = $env:USERNAME
    )

    if ([string]::IsNullOrEmpty($Text)) { return $Text }
    $result = $Text

    if (-not [string]::IsNullOrWhiteSpace($UserProfilePath)) {
        $normalized = $UserProfilePath.TrimEnd('\', '/')
        $jsonEscaped = $normalized.Replace('\', '\\')
        $forwardSlash = $normalized.Replace('\', '/')
        foreach ($candidate in @($jsonEscaped, $normalized, $forwardSlash) | Select-Object -Unique) {
            if (-not [string]::IsNullOrWhiteSpace($candidate)) {
                $result = [regex]::Replace(
                    $result,
                    [regex]::Escape($candidate),
                    '%USERPROFILE%',
                    [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
                )
            }
        }
    }

    if (-not [string]::IsNullOrWhiteSpace($UserName)) {
        $escapedUser = [regex]::Escape($UserName)
        $result = [regex]::Replace(
            $result,
            "\\\\Users\\\\$escapedUser(?=\\\\|`"|\s|$)",
            '\\Users\\<USER>',
            [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
        )
        $result = [regex]::Replace(
            $result,
            "\\Users\\$escapedUser(?=\\|`"|\s|$)",
            '\Users\<USER>',
            [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
        )
        $result = [regex]::Replace(
            $result,
            "/Users/$escapedUser(?=/|`"|\s|$)",
            '/Users/<USER>',
            [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
        )
    }

    return $result
}

function Get-AdapterRegistryVramMap {
    $map = [System.Collections.Generic.Dictionary[string, long]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $classPath = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
    if (-not (Test-Path -LiteralPath $classPath)) { return $map }

    foreach ($subKey in @(Get-ChildItem -LiteralPath $classPath -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -match '^\d{4}$' })) {
        try {
            $props = Get-ItemProperty -LiteralPath $subKey.PSPath -ErrorAction Stop
            if ($props.PSObject.Properties.Name -notcontains 'HardwareInformation.qwMemorySize') { continue }
            $rawMem = $props.'HardwareInformation.qwMemorySize'
            [long]$memBytes = 0
            if ($rawMem -is [byte[]] -and $rawMem.Length -ge 8) {
                $memBytes = [long][BitConverter]::ToUInt64($rawMem, 0)
            } elseif ($rawMem -is [uint64] -or $rawMem -is [int64] -or $rawMem -is [uint32] -or $rawMem -is [int32]) {
                $memBytes = [long]$rawMem
            }
            if ($memBytes -le 0) { continue }

            $names = [System.Collections.Generic.List[string]]::new()
            if ($props.PSObject.Properties.Name -contains 'DriverDesc' -and -not [string]::IsNullOrWhiteSpace([string]$props.DriverDesc)) {
                $names.Add(([string]$props.DriverDesc).Trim())
            }
            if ($props.PSObject.Properties.Name -contains 'HardwareInformation.AdapterString') {
                $rawName = $props.'HardwareInformation.AdapterString'
                $adapterString = if ($rawName -is [byte[]]) {
                    [System.Text.Encoding]::Unicode.GetString($rawName).Trim([char]0, ' ')
                } else {
                    ([string]$rawName).Trim()
                }
                if (-not [string]::IsNullOrWhiteSpace($adapterString)) { $names.Add($adapterString) }
            }
            foreach ($n in $names) {
                if (-not $map.ContainsKey($n) -or $memBytes -gt $map[$n]) {
                    $map[$n] = $memBytes
                }
            }
        } catch {
            # Ignore unreadable adapter registry entries.
        }
    }
    return $map
}

function Get-BeamFGEnvironmentDiagnostics {
    [CmdletBinding()]
    param([string]$GameRoot)

    $osBuild = 0
    try { $osBuild = [int][Environment]::OSVersion.Version.Build } catch { $osBuild = 0 }
    $osBuildSupported = ($osBuild -ge 19041)

    $hagsStatus = 'Unknown'
    try {
        $gdKey = Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name 'HwSchMode' -ErrorAction SilentlyContinue
        if ($null -ne $gdKey -and $gdKey.PSObject.Properties.Name -contains 'HwSchMode') {
            switch ([int]$gdKey.HwSchMode) {
                2 { $hagsStatus = 'Enabled' }
                1 { $hagsStatus = 'Disabled' }
                default { $hagsStatus = 'Unknown' }
            }
        }
    } catch {
        $hagsStatus = 'Unknown'
    }

    $beamNGRunning = $false
    try {
        $beamNGRunning = ($null -ne (Get-Process -Name 'BeamNG.drive.x64' -ErrorAction SilentlyContinue))
    } catch {
        $beamNGRunning = $false
    }

    $gpus = @()
    try {
        $vramMap = Get-AdapterRegistryVramMap
        $gpus = @(Get-CimInstance Win32_VideoController -ErrorAction Stop | ForEach-Object {
            $gpuName = ([string]$_.Name).Trim()
            [long]$fallbackBytes = 0
            if ($null -ne $_.AdapterRAM) {
                $fallbackBytes = [long]([uint64]$_.AdapterRAM)
            }
            [long]$ramBytes = if ($vramMap.ContainsKey($gpuName)) { $vramMap[$gpuName] } else { $fallbackBytes }
            [pscustomobject][ordered]@{
                name = $gpuName
                driverVersion = [string]$_.DriverVersion
                adapterRam = $ramBytes
                adapterRamBytes = $ramBytes
                adapterRamGB = [Math]::Round(($ramBytes / 1GB), 1)
            }
        })
    } catch {
        $gpus = @([pscustomobject][ordered]@{
            name = 'Unavailable'
            driverVersion = $null
            adapterRam = [long]0
            adapterRamBytes = [long]0
            adapterRamGB = 0.0
        })
    }

    $thirdPartyIndicators = [System.Collections.Generic.List[string]]::new()
    if (-not [string]::IsNullOrWhiteSpace($GameRoot)) {
        try {
            $binRoot = Join-Path $GameRoot 'Bin64'
            if (Test-Path -LiteralPath $binRoot -PathType Container) {
                foreach ($indicator in @('ReShade.ini', 'ReShade.log', 'SpecialK.ini', 'SpecialK64.dll', 'dxgi.ini')) {
                    if (Test-Path -LiteralPath (Join-Path $binRoot $indicator) -PathType Leaf) {
                        $thirdPartyIndicators.Add($indicator)
                    }
                }
            }
        } catch {
            # Non-fatal environment probe.
        }
    }

    return [pscustomobject][ordered]@{
        osBuild = $osBuild
        osBuildSupported = $osBuildSupported
        hagsStatus = $hagsStatus
        beamNGRunning = $beamNGRunning
        gpus = $gpus
        thirdPartyIndicators = $thirdPartyIndicators.ToArray()
    }
}

function Get-BeamFGDiagnosticSummary {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]$Status,
        $Environment
    )
    $issues = [System.Collections.Generic.List[string]]::new()
    $warnings = [System.Collections.Generic.List[string]]::new()
    if (-not [bool]$Status.installed) {
        $health = 'Not installed'
        if ($Status.PSObject.Properties.Name -contains 'hasResidue' -and [bool]$Status.hasResidue) {
            $warnings.Add('Leftover Beam-FG files or settings detected.')
        }
    } elseif ([bool]$Status.healthy) {
        $health = 'Installed and healthy'
    } else {
        $health = 'Attention required'
        if ($Status.PSObject.Properties.Name -contains 'stateRecoveredFromBackup' -and [bool]$Status.stateRecoveredFromBackup) { $issues.Add('The primary installation state was recovered from its backup.') }
        if ($Status.PSObject.Properties.Name -contains 'checks') {
            foreach ($check in @($Status.checks | Where-Object { -not [bool]$_.matchesInstalled })) { $issues.Add("Missing or modified: $($check.destination)") }
        }
    }

    $envInfo = $Environment
    if ($null -eq $envInfo -and $Status.PSObject.Properties.Name -contains 'gameRoot' -and -not [string]::IsNullOrWhiteSpace([string]$Status.gameRoot)) {
        try { $envInfo = Get-BeamFGEnvironmentDiagnostics -GameRoot ([string]$Status.gameRoot) } catch { $envInfo = $null }
    }
    if ($null -ne $envInfo) {
        if ($envInfo.PSObject.Properties.Name -contains 'osBuildSupported' -and -not [bool]$envInfo.osBuildSupported) {
            $warnings.Add("Windows build $($envInfo.osBuild) is older than the required build 19041 (Windows 10 2004+).")
        }
        if ($envInfo.PSObject.Properties.Name -contains 'hagsStatus' -and [string]$envInfo.hagsStatus -eq 'Disabled') {
            $warnings.Add('Hardware-accelerated GPU scheduling (HAGS) is disabled. DLSS-G requires HAGS enabled.')
        }
        if ($envInfo.PSObject.Properties.Name -contains 'beamNGRunning' -and [bool]$envInfo.beamNGRunning) {
            $warnings.Add('BeamNG.drive is currently running. Close it before installing, updating, or uninstalling.')
        }
        if ($envInfo.PSObject.Properties.Name -contains 'thirdPartyIndicators') {
            foreach ($indicator in @($envInfo.thirdPartyIndicators)) {
                $warnings.Add("Third-party injector indicator detected in Bin64: $indicator")
            }
        }
    }

    return [pscustomobject][ordered]@{
        health = $health
        version = [string]$Status.version
        profile = if ($Status.PSObject.Properties.Name -contains 'profile') { [string]$Status.profile } else { $null }
        issues = $issues.ToArray()
        warnings = $warnings.ToArray()
    }
}

function Copy-DiagnosticTextTail {
    param(
        [Parameter(Mandatory)][string]$Source,
        [Parameter(Mandatory)][string]$Destination,
        [int]$Lines = $script:DiagnosticTextTailLines,
        [switch]$Sanitize
    )
    if (-not (Test-Path -LiteralPath $Source -PathType Leaf)) { return $false }

    $tail = [System.Collections.Generic.Queue[string]]::new()
    $share = [System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete
    $stream = [System.IO.FileStream]::new($Source, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, $share)
    try {
        $reader = [System.IO.StreamReader]::new($stream, [System.Text.Encoding]::UTF8, $true)
        try {
            while (-not $reader.EndOfStream) {
                if ($tail.Count -ge $Lines) { $null = $tail.Dequeue() }
                $line = $reader.ReadLine()
                if ($Sanitize -and $null -ne $line) {
                    $line = Protect-BeamFGDiagnosticText -Text $line
                }
                $tail.Enqueue($line)
            }
        } finally {
            $reader.Dispose()
        }
    } finally {
        $stream.Dispose()
    }

    [System.IO.File]::WriteAllLines($Destination, $tail.ToArray(), [System.Text.UTF8Encoding]::new($false))
    return $true
}

function Copy-SanitizedDiagnosticFile {
    param(
        [Parameter(Mandatory)][string]$Source,
        [Parameter(Mandatory)][string]$Destination,
        [switch]$Sanitize
    )
    if (-not (Test-Path -LiteralPath $Source -PathType Leaf)) { return $false }
    if (-not $Sanitize) {
        Copy-Item -LiteralPath $Source -Destination $Destination -Force
        return $true
    }
    $text = [System.IO.File]::ReadAllText($Source, [System.Text.Encoding]::UTF8)
    $sanitized = Protect-BeamFGDiagnosticText -Text $text
    [System.IO.File]::WriteAllText($Destination, $sanitized, [System.Text.UTF8Encoding]::new($false))
    return $true
}

function Get-BeamFGNativeDiagnosticLogs {
    param([Parameter(Mandatory)][string]$GameRoot)

    $binRoot = Join-Path $GameRoot 'Bin64'
    $rendererLogRoot = Join-Path $binRoot 'FGNGEngine\logs'
    $beamFgLogRoot = Join-Path $binRoot 'Beam-FG\logs'
    $files = [System.Collections.Generic.List[System.IO.FileInfo]]::new()

    if (Test-Path -LiteralPath $binRoot -PathType Container) {
        foreach ($file in @(Get-ChildItem -LiteralPath $binRoot -File -Force -ErrorAction SilentlyContinue | Where-Object {
            if ($_.Name -match '^(Beam-FG|FrameGenNG|FGNG|RTXMFG).*\.(log|json|jsonl)$') { return $true }
            if ($_.Extension -ine '.log') { return $false }

            try {
                $share = [System.IO.FileShare]::ReadWrite -bor [System.IO.FileShare]::Delete
                $stream = [System.IO.FileStream]::new($_.FullName, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, $share)
                try {
                    $reader = [System.IO.StreamReader]::new($stream, [System.Text.Encoding]::UTF8, $true)
                    try { return ($reader.ReadLine() -match 'Beam-FG|FrameGenNG') } finally { $reader.Dispose() }
                } finally { $stream.Dispose() }
            } catch {
                return $false
            }
        })) {
            $files.Add($file)
        }
    }
    foreach ($logDir in @($rendererLogRoot, $beamFgLogRoot)) {
        if (Test-Path -LiteralPath $logDir -PathType Container) {
            foreach ($file in @(Get-ChildItem -LiteralPath $logDir -File -Force -ErrorAction SilentlyContinue | Where-Object { $_.Extension -match '^\.(log|json|jsonl)$' })) {
                $files.Add($file)
            }
        }
    }

    return @($files | Sort-Object LastWriteTime -Descending | Select-Object -First $script:DiagnosticNativeLogLimit)
}

function Get-BeamFGCrashDumpMetadata {
    $crashDumpRoot = Join-Path $env:LOCALAPPDATA 'CrashDumps'
    if (-not (Test-Path -LiteralPath $crashDumpRoot -PathType Container)) { return @() }

    return @(Get-ChildItem -LiteralPath $crashDumpRoot -Filter 'BeamNG.drive*.dmp' -File -Force -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending |
        Select-Object -First $script:DiagnosticCrashDumpLimit |
        ForEach-Object {
            $processId = $null
            if ($_.Name -match '\.(?<processId>\d+)\.dmp$') { $processId = [int]$Matches.processId }
            [pscustomobject][ordered]@{
                name = $_.Name
                processId = $processId
                sizeBytes = [long]$_.Length
                lastWriteTime = $_.LastWriteTime.ToString('o')
                path = $_.FullName
            }
        })
}

function Get-BeamFGBeamNGSettingsSnapshot {
    param([Parameter(Mandatory)][string]$UserRoot)

    $settingsPath = Join-Path $UserRoot 'settings\settings.json'
    if (-not (Test-Path -LiteralPath $settingsPath -PathType Leaf)) { return $null }

    try {
        $settings = ConvertFrom-BeamFGJsonFile -Path $settingsPath
    } catch {
        return [pscustomobject][ordered]@{ error = $_.Exception.Message }
    }

    $snapshot = [ordered]@{}
    foreach ($name in @(
        'GraphicAntialiasType',
        'GraphicUpscalingQuality',
        'GraphicHDREnabled',
        'GraphicHDROutputModeName',
        'GraphicDisplayModes',
        'GraphicDisplayResolutions',
        'GraphicDisplayRefreshRate',
        'GraphicFullscreen',
        'BeamNGFrameGenerationEnabled',
        'BeamNGFrameGenerationMultiplier',
        'BeamNGFramePacerEnabled',
        'BeamNGFramePacerTargetFps'
    )) {
        if (Test-BeamFGJsonProperty -Object $settings -Name $name) {
            $snapshot[$name] = Get-BeamFGJsonProperty -Object $settings -Name $name
        }
    }
    return [pscustomobject]$snapshot
}

function Export-BeamFGDiagnosticBundle {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string]$PackageRoot,
        [Parameter(Mandatory)][string]$GameRoot,
        [Parameter(Mandatory)][string]$UserRoot,
        [Parameter(Mandatory)]$Status,
        [switch]$IncludeRawPaths
    )
    $sanitize = -not $IncludeRawPaths
    $diagnosticRoot = Get-BeamFGDiagnosticRoot -UserRoot $UserRoot
    $exportsRoot = Join-Path $diagnosticRoot 'exports'
    $stageRoot = Join-Path $diagnosticRoot ('working-' + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $stageRoot,$exportsRoot -Force | Out-Null
    try {
        $environment = Get-BeamFGEnvironmentDiagnostics -GameRoot $GameRoot
        $report = [pscustomobject][ordered]@{
            schemaVersion = 1
            createdAt = (Get-Date).ToString('o')
            beamFGVersion = (Get-Content -LiteralPath (Join-Path $PackageRoot 'VERSION') -Raw).Trim()
            operatingSystem = [Environment]::OSVersion.VersionString
            powershellVersion = $PSVersionTable.PSVersion.ToString()
            pathsSanitized = $sanitize
            gpu = @($environment.gpus)
            environment = $environment
            gameRoot = [System.IO.Path]::GetFullPath($GameRoot)
            userRoot = [System.IO.Path]::GetFullPath($UserRoot)
            summary = Get-BeamFGDiagnosticSummary -Status $Status -Environment $environment
            status = $Status
            advancedDiagnostics = [bool](Get-BeamFGManagerSettings -UserRoot $UserRoot).advancedDiagnostics
        }
        $reportJson = $report | ConvertTo-Json -Depth 30
        if ($sanitize) { $reportJson = Protect-BeamFGDiagnosticText -Text $reportJson }
        [System.IO.File]::WriteAllText((Join-Path $stageRoot 'report.json'), $reportJson, [System.Text.UTF8Encoding]::new($false))

        $settingsPath = Join-Path (Join-Path $UserRoot 'Beam-FG') $script:SettingsFileName
        if (Test-Path -LiteralPath $settingsPath -PathType Leaf) { Copy-Item -LiteralPath $settingsPath -Destination (Join-Path $stageRoot 'manager-settings.json') -Force }
        $manifestPath = Join-Path $PackageRoot 'payload\manifest.json'
        if (Test-Path -LiteralPath $manifestPath -PathType Leaf) { Copy-Item -LiteralPath $manifestPath -Destination (Join-Path $stageRoot 'payload-manifest.json') -Force }
        if ($Status.PSObject.Properties.Name -contains 'statePath' -and -not [string]::IsNullOrWhiteSpace([string]$Status.statePath) -and (Test-Path -LiteralPath ([string]$Status.statePath) -PathType Leaf)) {
            Copy-SanitizedDiagnosticFile -Source ([string]$Status.statePath) -Destination (Join-Path $stageRoot 'install-state.json') -Sanitize:$sanitize | Out-Null
        }

        $beamngLogsRoot = Join-Path $stageRoot 'beamng-logs'
        New-Item -ItemType Directory -Path $beamngLogsRoot -Force | Out-Null
        foreach ($name in @('beamng.log','beamng.1.log')) {
            Copy-DiagnosticTextTail -Source (Join-Path $UserRoot $name) -Destination (Join-Path $beamngLogsRoot $name) -Sanitize:$sanitize | Out-Null
        }
        foreach ($name in @('beamng-launcher.log','beamng-launcher.1.log')) {
            Copy-DiagnosticTextTail -Source (Join-Path $UserRoot $name) -Destination (Join-Path $beamngLogsRoot $name) -Sanitize:$sanitize | Out-Null
        }

        $shutdownRoot = Join-Path $stageRoot 'shutdown'
        New-Item -ItemType Directory -Path $shutdownRoot -Force | Out-Null
        foreach ($name in @('frame_generation_shutdown.log','frame_generation_shutdown.signal','frame_generation_runtime.state')) {
            Copy-DiagnosticTextTail -Source (Join-Path $UserRoot "temp\$name") -Destination (Join-Path $shutdownRoot $name) -Sanitize:$sanitize | Out-Null
        }

        $settingsSnapshot = Get-BeamFGBeamNGSettingsSnapshot -UserRoot $UserRoot
        if ($null -ne $settingsSnapshot) {
            [System.IO.File]::WriteAllText(
                (Join-Path $stageRoot 'beamng-settings.json'),
                ($settingsSnapshot | ConvertTo-Json -Depth 10),
                [System.Text.UTF8Encoding]::new($false))
        }

        $crashDumps = @(Get-BeamFGCrashDumpMetadata)
        if ($crashDumps.Count -gt 0) {
            $crashJson = $crashDumps | ConvertTo-Json -Depth 10
            if ($sanitize) { $crashJson = Protect-BeamFGDiagnosticText -Text $crashJson }
            [System.IO.File]::WriteAllText(
                (Join-Path $stageRoot 'crash-dumps.json'),
                $crashJson,
                [System.Text.UTF8Encoding]::new($false))
        }

        $nativeConfigRoot = Join-Path $stageRoot 'native-config'
        New-Item -ItemType Directory -Path $nativeConfigRoot -Force | Out-Null
        foreach ($name in @('Beam-FG.ini','FGNGEngine.ini')) {
            $source = Join-Path (Join-Path $GameRoot 'Bin64') $name
            if (Test-Path -LiteralPath $source -PathType Leaf) { Copy-Item -LiteralPath $source -Destination (Join-Path $nativeConfigRoot $name) -Force }
        }
        $nativeLogsRoot = Join-Path $stageRoot 'native-logs'
        New-Item -ItemType Directory -Path $nativeLogsRoot -Force | Out-Null
        foreach ($file in @(Get-BeamFGNativeDiagnosticLogs -GameRoot $GameRoot)) {
            Copy-DiagnosticTextTail -Source $file.FullName -Destination (Join-Path $nativeLogsRoot $file.Name) -Sanitize:$sanitize | Out-Null
        }
        if ($report.advancedDiagnostics) {
            $capturePath = Join-Path $GameRoot 'Bin64\Beam-FG\logs\fsr-capture.bin'
            $capture = Get-Item -LiteralPath $capturePath -ErrorAction SilentlyContinue
            if ($null -ne $capture -and $capture.Length -gt 0 -and $capture.Length -le 193MB) {
                Copy-Item -LiteralPath $capture.FullName -Destination $nativeLogsRoot
            }
        }
        $managerLogsRoot = Join-Path $diagnosticRoot 'manager-logs'
        if (Test-Path -LiteralPath $managerLogsRoot -PathType Container) {
            $destination = Join-Path $stageRoot 'manager-logs'; New-Item -ItemType Directory -Path $destination -Force | Out-Null
            foreach ($file in @(Get-ChildItem -LiteralPath $managerLogsRoot -Filter '*.log' -File | Sort-Object LastWriteTime -Descending | Select-Object -First 7)) {
                Copy-SanitizedDiagnosticFile -Source $file.FullName -Destination (Join-Path $destination $file.Name) -Sanitize:$sanitize | Out-Null
            }
        }
        $updatesRoot = Join-Path $UserRoot 'Beam-FG\updates'
        if (Test-Path -LiteralPath $updatesRoot -PathType Container) {
            $destination = Join-Path $stageRoot 'transaction-logs'; New-Item -ItemType Directory -Path $destination -Force | Out-Null
            $index = 0
            foreach ($file in @(Get-ChildItem -LiteralPath $updatesRoot -Filter 'update.log' -Recurse -File -Force | Sort-Object LastWriteTime -Descending | Select-Object -First $script:DiagnosticTransactionLogLimit)) {
                Copy-SanitizedDiagnosticFile -Source $file.FullName -Destination (Join-Path $destination ("transaction-{0:d2}.log" -f $index)) -Sanitize:$sanitize | Out-Null
                $index++
            }
        }

        $zipPath = Join-Path $exportsRoot ("Beam-FG-Diagnostics-{0}-{1}.zip" -f (Get-Date -Format 'yyyyMMdd-HHmmss'), [Guid]::NewGuid().ToString('N').Substring(0, 6))
        Compress-Archive -Path (Join-Path $stageRoot '*') -DestinationPath $zipPath -CompressionLevel Optimal
        foreach ($old in @(Get-ChildItem -LiteralPath $exportsRoot -Filter 'Beam-FG-Diagnostics-*.zip' -File -Force | Sort-Object LastWriteTime -Descending | Select-Object -Skip $script:DiagnosticExportLimit)) {
            Remove-Item -LiteralPath $old.FullName -Force
        }
        return [pscustomobject][ordered]@{ path = $zipPath; sizeBytes = [long](Get-Item -LiteralPath $zipPath).Length }
    } finally {
        if (Test-Path -LiteralPath $stageRoot) { Remove-Item -LiteralPath $stageRoot -Recurse -Force }
    }
}

Export-ModuleMember -Function @(
    'Get-BeamFGManagerSettings',
    'Set-BeamFGAdvancedDiagnostics',
    'Set-BeamFGNativeDiagnosticLogging',
    'Sync-BeamFGNativeDiagnosticLogging',
    'Write-BeamFGDiagnosticLog',
    'Protect-BeamFGDiagnosticText',
    'Get-BeamFGEnvironmentDiagnostics',
    'Get-BeamFGDiagnosticSummary',
    'Export-BeamFGDiagnosticBundle'
)
