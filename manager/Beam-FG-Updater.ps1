[CmdletBinding()]
param([Parameter(Mandatory)][string]$RequestPath)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$script:FileMoveAttemptLimit = 20
$script:RetryDelayMilliseconds = 250
$script:ManagerExitAttemptLimit = 120

. (Join-Path $PSScriptRoot 'Core\Beam-FG.Json.ps1')

function Write-UpdateLog {
    param([Parameter(Mandatory)][string]$Message)
    $line = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  $Message"
    [System.IO.File]::AppendAllText($script:LogPath, "$line`r`n", [System.Text.UTF8Encoding]::new($false))
}

function Sync-NativeDiagnosticPreference {
    param(
        [Parameter(Mandatory)][string]$PackageRoot,
        [Parameter(Mandatory)][string]$GameRoot,
        [Parameter(Mandatory)][string]$UserRoot
    )

    $diagnosticsModule = Join-Path $PackageRoot 'manager\Beam-FG.Diagnostics.psm1'
    if (-not (Test-Path -LiteralPath $diagnosticsModule -PathType Leaf)) { return }
    Import-Module $diagnosticsModule -Force
    if ($null -ne (Get-Command Sync-BeamFGNativeDiagnosticLogging -ErrorAction SilentlyContinue)) {
        Sync-BeamFGNativeDiagnosticLogging -GameRoot $GameRoot -UserRoot $UserRoot | Out-Null
        return
    }
    if ($null -eq (Get-Command Set-BeamFGNativeDiagnosticLogging -ErrorAction SilentlyContinue)) { return }
    $settings = Get-BeamFGManagerSettings -UserRoot $UserRoot
    Set-BeamFGNativeDiagnosticLogging -GameRoot $GameRoot -Enabled ([bool]$settings.advancedDiagnostics) | Out-Null
}

function Invoke-WithFileRetry {
    param(
        [Parameter(Mandatory)][scriptblock]$Action,
        [Parameter(Mandatory)][string]$Description
    )
    $lastError = $null
    for ($attempt = 1; $attempt -le $script:FileMoveAttemptLimit; $attempt++) {
        try {
            & $Action
            return
        } catch {
            $lastError = $_.Exception.Message
            if ($attempt -lt $script:FileMoveAttemptLimit) {
                Start-Sleep -Milliseconds $script:RetryDelayMilliseconds
            }
        }
    }
    throw "$Description failed after $script:FileMoveAttemptLimit attempts: $lastError"
}

function Test-PathInsideRoot {
    param([Parameter(Mandatory)][string]$Path, [Parameter(Mandatory)][string]$Root)
    $full = [System.IO.Path]::GetFullPath($Path).TrimEnd('\')
    $allowed = [System.IO.Path]::GetFullPath($Root).TrimEnd('\')
    return $full.StartsWith($allowed + '\', [System.StringComparison]::OrdinalIgnoreCase)
}

function Clear-DirectoryContents {
    param([Parameter(Mandatory)][string]$Path)
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) { return }
    foreach ($item in Get-ChildItem -LiteralPath $Path -Force) {
        $target = $item.FullName
        Invoke-WithFileRetry -Description "Remove $target" -Action {
            Remove-Item -LiteralPath $target -Recurse -Force
        }
    }
}

function Copy-DirectoryContents {
    param([Parameter(Mandatory)][string]$Source, [Parameter(Mandatory)][string]$Destination)
    New-Item -ItemType Directory -Path $Destination -Force | Out-Null
    foreach ($item in Get-ChildItem -LiteralPath $Source -Force) {
        $sourceItem = $item.FullName
        Invoke-WithFileRetry -Description "Copy $sourceItem to $Destination" -Action {
            Copy-Item -LiteralPath $sourceItem -Destination $Destination -Recurse -Force
        }
    }
}

function Remove-CompletedUpdateArtifacts {
    param(
        [Parameter(Mandatory)][string]$WorkRoot,
        [Parameter(Mandatory)][string]$UserRoot
    )
    $updatesRoot = Join-Path $UserRoot 'Beam-FG\updates'
    if (-not (Test-PathInsideRoot -Path $WorkRoot -Root $updatesRoot)) { return }

    try {
        $extractedPath = Join-Path $WorkRoot 'extracted'
        if (Test-Path -LiteralPath $extractedPath) {
            Remove-Item -LiteralPath $extractedPath -Recurse -Force
        }
        foreach ($artifact in @(Get-ChildItem -LiteralPath $WorkRoot -File -Force -ErrorAction SilentlyContinue | Where-Object {
            $_.Extension -in @('.zip', '.sha256')
        })) {
            Remove-Item -LiteralPath $artifact.FullName -Force
        }

        if (Test-Path -LiteralPath $updatesRoot -PathType Container) {
            $resolvedCurrent = [System.IO.Path]::GetFullPath($WorkRoot).TrimEnd('\')
            $oldDirs = @(Get-ChildItem -LiteralPath $updatesRoot -Directory -Force -ErrorAction SilentlyContinue | Where-Object {
                ($_.Name -like 'pending-*' -or $_.Name -like 'restore-*') -and
                [System.IO.Path]::GetFullPath($_.FullName).TrimEnd('\') -ne $resolvedCurrent
            } | Sort-Object LastWriteTime -Descending)
            foreach ($oldDir in @($oldDirs | Select-Object -Skip 5)) {
                if (Test-PathInsideRoot -Path $oldDir.FullName -Root $updatesRoot) {
                    Remove-Item -LiteralPath $oldDir.FullName -Recurse -Force
                }
            }
        }
    } catch {
        Write-UpdateLog -Message "Cleanup warning: $($_.Exception.Message)"
    }
}

function Set-PreservedFrameGenerationSettings {
    param([Parameter(Mandatory)]$Snapshot)
    if (-not [bool]$Snapshot.available) { return }
    $settingsPath = [string]$Snapshot.path
    if (-not (Test-Path -LiteralPath $settingsPath -PathType Leaf)) { throw "Settings file is missing after update: $settingsPath" }
    $settings = ConvertFrom-BeamFGJsonFile -Path $settingsPath
    if ([bool]$Snapshot.enabledExists) {
        Set-BeamFGJsonProperty -Object $settings -Name 'BeamNGFrameGenerationEnabled' -Value ([bool]$Snapshot.enabled)
    }
    if ([bool]$Snapshot.multiplierExists) {
        Set-BeamFGJsonProperty -Object $settings -Name 'BeamNGFrameGenerationMultiplier' -Value ([int]$Snapshot.multiplier)
    }
    if ($Snapshot.PSObject.Properties.Name -contains 'framePacerEnabledExists' -and [bool]$Snapshot.framePacerEnabledExists) {
        Set-BeamFGJsonProperty -Object $settings -Name 'BeamNGFramePacerEnabled' -Value ([bool]$Snapshot.framePacerEnabled)
    }
    if ($Snapshot.PSObject.Properties.Name -contains 'framePacerTargetFpsExists' -and [bool]$Snapshot.framePacerTargetFpsExists) {
        Set-BeamFGJsonProperty -Object $settings -Name 'BeamNGFramePacerTargetFps' -Value ([int]$Snapshot.framePacerTargetFps)
    }
    $json = $settings | ConvertTo-Json -Depth 100
    [System.IO.File]::WriteAllText($settingsPath, $json, [System.Text.UTF8Encoding]::new($false))
}

function Write-TransactionResult {
    param([Parameter(Mandatory)]$TransactionResult, [Parameter(Mandatory)][string]$Path)
    $json = $TransactionResult | ConvertTo-Json -Depth 10
    [System.IO.File]::WriteAllText($Path, $json, [System.Text.UTF8Encoding]::new($false))
}

function Wait-ForManagerExit {
    param([Parameter(Mandatory)][int]$ProcessId)
    if ($ProcessId -le 0 -or $ProcessId -eq $PID) { return }

    for ($attempt = 0; $attempt -lt $script:ManagerExitAttemptLimit; $attempt++) {
        if ($null -eq (Get-Process -Id $ProcessId -ErrorAction SilentlyContinue)) { return }
        Start-Sleep -Milliseconds $script:RetryDelayMilliseconds
    }
    throw 'The previous manager process did not close in time.'
}

function Show-TransactionResult {
    param([string]$Text, [string]$Title, [string]$Icon)
    if ([bool]$script:Request.silent) { return }
    Add-Type -AssemblyName System.Windows.Forms
    [System.Windows.Forms.MessageBox]::Show($Text, $Title, 'OK', $Icon) | Out-Null
}

$requestFullPath = [System.IO.Path]::GetFullPath($RequestPath)
if (-not (Test-Path -LiteralPath $requestFullPath -PathType Leaf)) { throw "Update request not found: $requestFullPath" }
$script:Request = Get-Content -LiteralPath $requestFullPath -Raw | ConvertFrom-Json
$workRoot = Split-Path -Parent $requestFullPath
$script:LogPath = Join-Path $workRoot 'update.log'
$resultPath = Join-Path $workRoot 'update-result.json'
$packageRoot = [System.IO.Path]::GetFullPath([string]$script:Request.packageRoot).TrimEnd('\')
$stagedPackageRoot = [System.IO.Path]::GetFullPath([string]$script:Request.stagedPackageRoot).TrimEnd('\')
$gameRoot = [System.IO.Path]::GetFullPath([string]$script:Request.gameRoot).TrimEnd('\')
$userRoot = [System.IO.Path]::GetFullPath([string]$script:Request.userRoot).TrimEnd('\')
$packageBackupRoot = $null
$backupParent = $null
$wasInstalled = $false
$oldUninstalled = $false
$packageSwapped = $false
$profile = $null
$oldVersion = $null
$settingsSnapshot = [pscustomobject]@{ available = $false }
$operation = if ($script:Request.PSObject.Properties.Name -contains 'operation') { [string]$script:Request.operation } else { 'update' }
$desiredInstalled = $null
$desiredProfile = $null
$desiredSettings = $null

try {
    Write-UpdateLog -Message "Starting $operation transaction to v$($script:Request.expectedVersion)."
    if (-not (Test-PathInsideRoot -Path $packageRoot -Root $gameRoot)) { throw 'The package folder is outside the BeamNG root.' }
    if (-not (Test-PathInsideRoot -Path $stagedPackageRoot -Root $userRoot)) { throw 'The staged package is outside the BeamNG user folder.' }
    if ((Split-Path -Leaf $packageRoot) -ne 'Beam-FG') { throw 'The active package folder must be named Beam-FG.' }
    if ((Split-Path -Leaf $stagedPackageRoot) -ne 'Beam-FG') { throw 'The staged package folder must be named Beam-FG.' }
    foreach ($required in @(
        (Join-Path $packageRoot 'manager\Beam-FG.Core.psm1'),
        (Join-Path $stagedPackageRoot 'manager\Beam-FG.Core.psm1'),
        (Join-Path $stagedPackageRoot 'VERSION')
    )) {
        if (-not (Test-Path -LiteralPath $required -PathType Leaf)) { throw "Required update file not found: $required" }
    }
    $stagedVersion = (Get-Content -LiteralPath (Join-Path $stagedPackageRoot 'VERSION') -Raw).Trim()
    $stagedUpdateModule = Import-Module (Join-Path $stagedPackageRoot 'manager\Beam-FG.Update.psm1') -Force -PassThru
    try {
        if ((& "$($stagedUpdateModule.Name)\Compare-BeamFGVersion" -Left $stagedVersion -Right ([string]$script:Request.expectedVersion)) -ne 0) {
            throw "Staged version $stagedVersion does not match the requested version $($script:Request.expectedVersion)."
        }
        & "$($stagedUpdateModule.Name)\Assert-BeamFGStagedPackage" -PackageRoot $stagedPackageRoot -ExpectedVersion $stagedVersion
    } finally {
        Remove-Module $stagedUpdateModule.Name -Force -ErrorAction SilentlyContinue
    }

    Wait-ForManagerExit -ProcessId ([int]$script:Request.managerProcessId)

    $oldCorePath = Join-Path $packageRoot 'manager\Beam-FG.Core.psm1'
    Import-Module $oldCorePath -Force
    $oldVersion = Get-BeamFGVersion
    $status = Get-BeamFGStatus -GameRoot $gameRoot -LauncherIni ([string]$script:Request.launcherIni)
    $wasInstalled = [bool]$status.installed
    if ($wasInstalled) {
        $state = Get-Content -LiteralPath ([string]$status.statePath) -Raw | ConvertFrom-Json
        $profile = [string]$state.profile
        $settingsPath = [string]$state.settingsPath
        $settings = ConvertFrom-BeamFGJsonFile -Path $settingsPath
        $enabledExists = Test-BeamFGJsonProperty -Object $settings -Name 'BeamNGFrameGenerationEnabled'
        $multiplierExists = Test-BeamFGJsonProperty -Object $settings -Name 'BeamNGFrameGenerationMultiplier'
        $pacerEnabledExists = Test-BeamFGJsonProperty -Object $settings -Name 'BeamNGFramePacerEnabled'
        $pacerTargetFpsExists = Test-BeamFGJsonProperty -Object $settings -Name 'BeamNGFramePacerTargetFps'
        $settingsSnapshot = [pscustomobject]@{
            available = $true
            path = $settingsPath
            enabledExists = $enabledExists
            enabled = if ($enabledExists) { [bool](Get-BeamFGJsonProperty -Object $settings -Name 'BeamNGFrameGenerationEnabled') } else { $false }
            multiplierExists = $multiplierExists
            multiplier = if ($multiplierExists) { [int](Get-BeamFGJsonProperty -Object $settings -Name 'BeamNGFrameGenerationMultiplier') } else { 2 }
            framePacerEnabledExists = $pacerEnabledExists
            framePacerEnabled = if ($pacerEnabledExists) { [bool](Get-BeamFGJsonProperty -Object $settings -Name 'BeamNGFramePacerEnabled') } else { $false }
            framePacerTargetFpsExists = $pacerTargetFpsExists
            framePacerTargetFps = if ($pacerTargetFpsExists) { [int](Get-BeamFGJsonProperty -Object $settings -Name 'BeamNGFramePacerTargetFps') } else { 120 }
        }
    }

    $desiredInstalled = if ($script:Request.PSObject.Properties.Name -contains 'targetInstalled') { [bool]$script:Request.targetInstalled } else { $wasInstalled }
    $desiredProfile = if ($script:Request.PSObject.Properties.Name -contains 'targetProfile' -and -not [string]::IsNullOrWhiteSpace([string]$script:Request.targetProfile)) { [string]$script:Request.targetProfile } else { $profile }
    $desiredSettings = if ($script:Request.PSObject.Properties.Name -contains 'targetSettings' -and $null -ne $script:Request.targetSettings) { $script:Request.targetSettings } else { $settingsSnapshot }

    $restoreReason = if ($operation -eq 'restore') { 'before-restore' } else { 'before-update' }
    New-BeamFGRestorePoint -UserRoot $userRoot -Reason $restoreReason -GameRoot $gameRoot -LauncherIni ([string]$script:Request.launcherIni) | Out-Null
    Write-UpdateLog -Message "Created a durable $restoreReason restore point."

    $backupParent = Join-Path $userRoot ('Beam-FG\package-backups\' + (Get-Date -Format 'yyyyMMdd-HHmmss') + "-v$oldVersion-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Path $backupParent -Force | Out-Null
    Copy-Item -LiteralPath $packageRoot -Destination $backupParent -Recurse -Force
    $packageBackupRoot = Join-Path $backupParent 'Beam-FG'
    Write-UpdateLog -Message "Package backup created at $packageBackupRoot."

    Remove-Module Beam-FG.Core -Force -ErrorAction SilentlyContinue

    $stagedCorePath = Join-Path $stagedPackageRoot 'manager\Beam-FG.Core.psm1'
    Import-Module $stagedCorePath -Force
    if ($wasInstalled) {
        Uninstall-BeamFG -GameRoot $gameRoot -LauncherIni ([string]$script:Request.launcherIni) -SkipRestorePoint | Out-Null
        $oldUninstalled = $true
        Write-UpdateLog -Message "Uninstalled v$oldVersion with the validated v$stagedVersion migration logic and restored the original game files."
    }
    Remove-Module Beam-FG.Core -Force -ErrorAction SilentlyContinue

    $packageSwapped = $true
    Clear-DirectoryContents -Path $packageRoot
    Copy-DirectoryContents -Source $stagedPackageRoot -Destination $packageRoot
    Write-UpdateLog -Message 'Replaced the package folder.'

    $newCorePath = Join-Path $packageRoot 'manager\Beam-FG.Core.psm1'
    Import-Module $newCorePath -Force
    if ($desiredInstalled) {
        Install-BeamFG -GameRoot $gameRoot -LauncherIni ([string]$script:Request.launcherIni) -Profile $desiredProfile -SkipRestorePoint | Out-Null
        Set-PreservedFrameGenerationSettings -Snapshot $desiredSettings
        Sync-NativeDiagnosticPreference -PackageRoot $packageRoot -GameRoot $gameRoot -UserRoot $userRoot
        $installedStatus = Get-BeamFGStatus -GameRoot $gameRoot -LauncherIni ([string]$script:Request.launcherIni)
        if (-not [bool]$installedStatus.installed -or -not [bool]$installedStatus.healthy) {
            $invalidTargets = if ($installedStatus.PSObject.Properties.Name -contains 'checks') {
                @($installedStatus.checks | Where-Object { -not $_.matchesInstalled }).Count
            } else {
                0
            }
            throw "The updated installation failed verification: $invalidTargets item(s) are missing or modified."
        }
        Write-UpdateLog -Message "Installed v$stagedVersion with profile $desiredProfile and restored the selected Frame Generation settings."
    }

    if (-not [string]::IsNullOrWhiteSpace([string]$backupParent) -and (Test-Path -LiteralPath $backupParent)) {
        Remove-Item -LiteralPath $backupParent -Recurse -Force
        $packageBackupRoot = $null
        Write-UpdateLog -Message 'Removed the temporary package rollback copy after the successful transaction.'
    }
    Remove-CompletedUpdateArtifacts -WorkRoot $workRoot -UserRoot $userRoot
    $transactionResult = [pscustomobject][ordered]@{ success = $true; operation = $operation; fromVersion = $oldVersion; toVersion = $stagedVersion; packageBackup = $packageBackupRoot; log = $script:LogPath }
    Write-TransactionResult -TransactionResult $transactionResult -Path $resultPath
    Write-UpdateLog -Message 'Update completed successfully.'
    $successTitle = if ($operation -eq 'restore') { 'Restore complete' } else { 'Beam-FG update complete' }
    $successText = if ($operation -eq 'restore') { "Beam-FG was restored to v$stagedVersion.`r`n`r`nA safety restore point of the previous state was kept." } else { "Beam-FG was updated to v$stagedVersion.`r`n`r`nYour Frame Generation settings were preserved." }
    Show-TransactionResult -Text $successText -Title $successTitle -Icon 'Information'
    if ([bool]$script:Request.restartManager -and -not [bool]$script:Request.silent) {
        $managerLauncher = Join-Path $packageRoot 'Beam-FG Manager.vbs'
        Start-Process -FilePath 'wscript.exe' -ArgumentList ('"{0}"' -f $managerLauncher.Replace('"', '""'))
    }
    exit 0
} catch {
    $updateError = $_.Exception.Message
    Write-UpdateLog -Message "Update failed: $updateError"
    $rollbackError = $null
    try {
        Remove-Module Beam-FG.Core -Force -ErrorAction SilentlyContinue
        if ($packageSwapped -and (Test-Path -LiteralPath $packageRoot)) {
            $newCore = Join-Path $packageRoot 'manager\Beam-FG.Core.psm1'
            if (Test-Path -LiteralPath $newCore -PathType Leaf) {
                Import-Module $newCore -Force
                $newStatus = Get-BeamFGStatus -GameRoot $gameRoot -LauncherIni ([string]$script:Request.launcherIni)
                if ([bool]$newStatus.installed) { Uninstall-BeamFG -GameRoot $gameRoot -LauncherIni ([string]$script:Request.launcherIni) -SkipRestorePoint | Out-Null }
                Remove-Module Beam-FG.Core -Force -ErrorAction SilentlyContinue
            }
            Clear-DirectoryContents -Path $packageRoot
        }
        if (-not [string]::IsNullOrWhiteSpace([string]$packageBackupRoot) -and (Test-Path -LiteralPath $packageBackupRoot)) {
            Copy-DirectoryContents -Source $packageBackupRoot -Destination $packageRoot
        }
        if ($wasInstalled) {
            $oldCore = Join-Path $packageRoot 'manager\Beam-FG.Core.psm1'
            Import-Module $oldCore -Force
            $oldStatus = Get-BeamFGStatus -GameRoot $gameRoot -LauncherIni ([string]$script:Request.launcherIni)
            if (-not [bool]$oldStatus.installed) { Install-BeamFG -GameRoot $gameRoot -LauncherIni ([string]$script:Request.launcherIni) -Profile $profile -SkipRestorePoint | Out-Null }
            Set-PreservedFrameGenerationSettings -Snapshot $settingsSnapshot
        }
        if (-not [string]::IsNullOrWhiteSpace([string]$backupParent) -and (Test-Path -LiteralPath $backupParent)) {
            Remove-Item -LiteralPath $backupParent -Recurse -Force
            $packageBackupRoot = $null
        }
        Write-UpdateLog -Message 'Rollback completed successfully.'
    } catch {
        $rollbackError = $_.Exception.Message
        Write-UpdateLog -Message "Rollback failed: $rollbackError"
    }
    $transactionResult = [pscustomobject][ordered]@{ success = $false; error = $updateError; rollbackError = $rollbackError; packageBackup = $packageBackupRoot; log = $script:LogPath }
    Write-TransactionResult -TransactionResult $transactionResult -Path $resultPath
    $message = "The $operation could not be completed.`r`n`r`n$updateError"
    if ($null -eq $rollbackError) { $message += "`r`n`r`nThe previous version was restored." } else { $message += "`r`n`r`nAutomatic rollback also failed: $rollbackError`r`nPackage backup: $packageBackupRoot" }
    Show-TransactionResult -Text $message -Title 'Beam-FG update failed' -Icon 'Error'
    exit 1
}
