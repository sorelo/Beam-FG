[CmdletBinding()]
param(
    [ValidateSet('Gui', 'Install', 'Reinstall', 'Uninstall', 'Status', 'CheckUpdate')]
    [string]$Action = 'Gui',
    [string]$GameRoot,
    [string]$LauncherIni,
    [ValidateSet('Auto', 'LegacyRTX', 'NativeRTX', 'Universal')]
    [string]$Profile = 'Auto'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$script:ProfileSpecified = $PSBoundParameters.ContainsKey('Profile')
Import-Module (Join-Path $PSScriptRoot 'Beam-FG.Core.psm1') -Force -DisableNameChecking
Import-Module (Join-Path $PSScriptRoot 'Beam-FG.Update.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'Beam-FG.Diagnostics.psm1') -Force
Import-Module (Join-Path $PSScriptRoot 'Beam-FG.Ui.psm1') -Force

function Format-StatusText {
    param($Status)
    if (-not [bool]$Status.installed) {
        if ($Status.PSObject.Properties.Name -contains 'hasResidue' -and [bool]$Status.hasResidue) {
            $count = @($Status.residualItems).Count
            return "Leftover files or settings detected`r`nSelect Uninstall to remove $count leftover Beam-FG item(s)."
        }
        return "Not installed`r`nThe game has not been modified by this package."
    }
    if ([bool]$Status.healthy) {
        return "Installed and healthy`r`nVersion $($Status.version) · $($Status.profile) · $($Status.gpu)"
    }
    if ([bool]$Status.stateRecoveredFromBackup) {
        return "Recovery state loaded`r`nUse Uninstall, then Install to rebuild the installation state."
    }
    $broken = @($Status.checks | Where-Object { -not $_.matchesInstalled }).Count
    return "Installation files changed`r`nUse Uninstall, then Install to restore $broken item(s)."
}

function Get-UninstallBackupPath {
    param([AllowNull()]$Summary)

    foreach ($item in @($Summary)) {
        if ($null -eq $item) { continue }
        $backupProperty = $item.PSObject.Properties['backupKept']
        if ($null -ne $backupProperty) {
            return [string]$backupProperty.Value
        }
    }
    return $null
}

function Sync-NativeDiagnosticPreference {
    param([Parameter(Mandatory)]$InstallationState)

    Sync-BeamFGNativeDiagnosticLogging `
        -GameRoot ([string]$InstallationState.gameRoot) `
        -UserRoot ([string]$InstallationState.userRoot) | Out-Null
}

function Invoke-CommandLineAction {
    switch ($Action) {
        'Install' {
            $installationState = Install-BeamFG -GameRoot $GameRoot -LauncherIni $LauncherIni -Profile $Profile
            Sync-NativeDiagnosticPreference -InstallationState $installationState
            Write-Host "Beam-FG $($installationState.version) installed with profile $($installationState.profile)." -ForegroundColor Green
            Write-Host 'Important for NVIDIA GPUs: Make sure Smooth Motion is turned OFF in the NVIDIA App (both Global and BeamNG.drive profiles) to avoid severe VRAM leaks and visual artifacts.' -ForegroundColor Yellow
        }
        'Reinstall' {
            $reinstallParams = @{ GameRoot = $GameRoot; LauncherIni = $LauncherIni }
            if ($script:ProfileSpecified) { $reinstallParams['Profile'] = $Profile }
            $installationState = Reinstall-BeamFG @reinstallParams
            Sync-NativeDiagnosticPreference -InstallationState $installationState
            Write-Host "Beam-FG $($installationState.version) reinstalled successfully." -ForegroundColor Green
        }
        'Uninstall' {
            $uninstallSummary = Uninstall-BeamFG -GameRoot $GameRoot -LauncherIni $LauncherIni
            Write-Host 'Beam-FG uninstalled. The original files were restored.' -ForegroundColor Green
            $backupKept = Get-UninstallBackupPath -Summary $uninstallSummary
            if (-not [string]::IsNullOrWhiteSpace($backupKept)) {
                Write-Host "Backup preserved: $backupKept"
            }
        }
        'Status' {
            Get-BeamFGStatus -GameRoot $GameRoot -LauncherIni $LauncherIni | ConvertTo-Json -Depth 10
        }
        'CheckUpdate' {
            $currentVersion = Get-BeamFGVersion
            Get-BeamFGUpdateInfo -CurrentVersion $currentVersion -IncludePrerelease:$false | ConvertTo-Json -Depth 10
        }
    }
}

if ($Action -ne 'Gui') {
    try {
        Invoke-CommandLineAction
        exit 0
    } catch {
        Write-Host "Error: $($_.Exception.Message)" -ForegroundColor Red
        exit 1
    }
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

$colors = @{
    Window = [System.Drawing.SystemColors]::Window
    Panel = [System.Drawing.SystemColors]::Window
    PanelRaised = [System.Drawing.SystemColors]::Control
    Border = [System.Drawing.SystemColors]::ActiveBorder
    Text = [System.Drawing.SystemColors]::WindowText
    Muted = [System.Drawing.SystemColors]::GrayText
    Accent = [System.Drawing.Color]::FromArgb(0, 102, 153)
    AccentHover = [System.Drawing.Color]::FromArgb(0, 84, 126)
    Success = [System.Drawing.Color]::FromArgb(0, 128, 0)
    Warning = [System.Drawing.Color]::FromArgb(191, 112, 0)
    Danger = [System.Drawing.Color]::FromArgb(192, 0, 0)
}

$initialLayout = Get-BeamFGManagerLayout -StatusHeight 38

$form = New-Object System.Windows.Forms.Form
$form.Text = "Beam-FG v$(Get-BeamFGVersion)"
$form.StartPosition = 'CenterScreen'
$form.ClientSize = New-Object System.Drawing.Size(470, $initialLayout.FormHeight)
$form.BackColor = $colors.Window
$form.ForeColor = $colors.Text
$form.Font = New-Object System.Drawing.Font('Segoe UI', 9)
$form.MaximizeBox = $false
$form.MinimizeBox = $false
$form.ShowIcon = $false
$form.FormBorderStyle = 'FixedDialog'

$statusDot = New-Object System.Windows.Forms.Label
$statusDot.Text = '●'
$statusDot.Location = New-Object System.Drawing.Point(14, $initialLayout.StatusTop)
$statusDot.Size = New-Object System.Drawing.Size(16, 18)
$statusDot.Font = New-Object System.Drawing.Font('Segoe UI', 10)
$statusDot.ForeColor = $colors.Muted
$form.Controls.Add($statusDot)

$statusText = New-Object System.Windows.Forms.Label
$statusText.Text = 'Checking…'
$statusText.Location = New-Object System.Drawing.Point(31, $initialLayout.StatusTop)
$statusText.Size = New-Object System.Drawing.Size(408, $initialLayout.StatusHeight)
$statusText.ForeColor = $colors.Text
$form.Controls.Add($statusText)

function New-ActionButton {
    param([string]$Text, [int]$X, [int]$Width)
    return New-BeamFGButton -Text $Text -X $X -Y $initialLayout.ActionTop -Width $Width -Height 30 -Colors $colors -Style Secondary
}

$installButton = New-ActionButton -Text 'Install' -X 31 -Width 160
$uninstallButton = New-ActionButton -Text 'Uninstall' -X 199 -Width 160
$form.Controls.AddRange(@($installButton, $uninstallButton))

$updateButton = New-BeamFGButton -Text 'Check for updates' -X 31 -Y $initialLayout.UpdateTop -Width 328 -Height 30 -Colors $colors
$form.Controls.Add($updateButton)

function Set-UpdateButtonState {
    param(
        [Parameter(Mandatory)][string]$Text,
        [bool]$Enabled = $true,
        [bool]$UpdateAvailable = $false
    )

    $updateButton.Text = $Text
    $updateButton.Enabled = $Enabled
    $updateButton.ForeColor = if ($UpdateAvailable) { $colors.Danger } else { $colors.Text }
}

$restorePointsButton = New-BeamFGButton -Text 'Restore points…' -X 31 -Y $initialLayout.SecondaryActionTop -Width 130 -Height 28 -Colors $colors
$diagnosticButton = New-BeamFGButton -Text 'Diagnostics…' -X 169 -Y $initialLayout.SecondaryActionTop -Width 112 -Height 28 -Colors $colors
$detailsButton = New-BeamFGButton -Text 'Details ▸' -X 289 -Y $initialLayout.SecondaryActionTop -Width 70 -Height 28 -Colors $colors
$form.Controls.AddRange(@($restorePointsButton, $diagnosticButton, $detailsButton))

$footer = New-Object System.Windows.Forms.Panel
$footer.Location = New-Object System.Drawing.Point(0, $initialLayout.FooterTop)
$footer.Size = New-Object System.Drawing.Size(470, 56)
$footer.BackColor = [System.Drawing.SystemColors]::Control
$form.Controls.Add($footer)

$footerLine = New-Object System.Windows.Forms.Panel
$footerLine.Location = New-Object System.Drawing.Point(0, 0)
$footerLine.Size = New-Object System.Drawing.Size(470, 1)
$footerLine.BackColor = [System.Drawing.SystemColors]::ActiveBorder
$footer.Controls.Add($footerLine)

function Open-BeamFGWebPage {
    param([Parameter(Mandatory)][string]$Url)

    try {
        $startInfo = New-Object System.Diagnostics.ProcessStartInfo
        $startInfo.FileName = $Url
        $startInfo.UseShellExecute = $true
        [System.Diagnostics.Process]::Start($startInfo) | Out-Null
    } catch {
        [System.Windows.Forms.MessageBox]::Show(
            "Unable to open the web page.`r`n`r`n$Url",
            'Unable to open link',
            'OK',
            'Warning'
        ) | Out-Null
    }
}

function New-FooterLink {
    param(
        [Parameter(Mandatory)][string]$Text,
        [Parameter(Mandatory)][string]$Url,
        [Parameter(Mandatory)][int]$X
    )

    $link = New-Object System.Windows.Forms.LinkLabel
    $link.Text = $Text
    $link.AutoSize = $true
    $link.Location = New-Object System.Drawing.Point($X, 20)
    $link.Font = New-Object System.Drawing.Font('Segoe UI', 8.25)
    $link.LinkColor = [System.Drawing.SystemColors]::HotTrack
    $link.ActiveLinkColor = [System.Drawing.SystemColors]::Highlight
    $link.Add_LinkClicked({ Open-BeamFGWebPage -Url $Url }.GetNewClosure())
    return $link
}

$releaseLink = New-FooterLink -Text 'GitHub releases' -Url 'https://github.com/sorelo/Beam-FG/releases/latest' -X 31
$helpLink = New-FooterLink -Text 'Help' -Url 'https://github.com/sorelo/Beam-FG#readme' -X 132
$footer.Controls.AddRange(@($releaseLink, $helpLink))

$closeButton = New-BeamFGButton -Text 'Close' -X 363 -Y 14 -Width 82 -Height 28 -Colors $colors -DialogResult Cancel
$footer.Controls.Add($closeButton)
$form.CancelButton = $closeButton

$logBox = New-Object System.Windows.Forms.TextBox
$logBox.Location = New-Object System.Drawing.Point(31, $initialLayout.LogTop)
$logBox.Size = New-Object System.Drawing.Size(408, 130)
$logBox.Multiline = $true
$logBox.ReadOnly = $true
$logBox.Visible = $false
$logBox.ScrollBars = 'Vertical'
$logBox.BorderStyle = 'FixedSingle'
$logBox.BackColor = [System.Drawing.SystemColors]::Window
$logBox.ForeColor = $colors.Text
$logBox.Font = New-Object System.Drawing.Font('Consolas', 8.5)
$form.Controls.Add($logBox)

$script:resolvedGameRoot = $null
$script:resolvedUserRoot = $null
$script:hasResidualOnly = $false
$script:updateInfo = $null
$script:updateRunspace = $null
$script:updatePowerShell = $null
$script:updateAsyncResult = $null
$script:updateCheckWasManual = $false
$script:detailsExpanded = $false
$script:isBusy = $false

function Update-MainLayout {
    $preferredStatusHeight = $statusText.GetPreferredSize(
        [System.Drawing.Size]::new($statusText.Width, 0)
    ).Height
    $layout = Get-BeamFGManagerLayout -StatusHeight $preferredStatusHeight -Expanded $script:detailsExpanded

    $form.SuspendLayout()
    try {
        $statusText.Height = $layout.StatusHeight
        foreach ($button in @($installButton, $uninstallButton)) {
            $button.Top = $layout.ActionTop
        }
        $updateButton.Top = $layout.UpdateTop
        foreach ($button in @($restorePointsButton, $diagnosticButton, $detailsButton)) {
            $button.Top = $layout.SecondaryActionTop
        }
        $logBox.Top = $layout.LogTop
        $footer.Top = $layout.FooterTop
        $form.ClientSize = New-Object System.Drawing.Size(470, $layout.FormHeight)
    } finally {
        $form.ResumeLayout($true)
    }
}

function Set-DetailsExpanded {
    param([Parameter(Mandatory)][bool]$Expanded)

    $script:detailsExpanded = $Expanded
    $logBox.Visible = $Expanded
    $detailsButton.Text = if ($Expanded) { 'Details ▾' } else { 'Details ▸' }
    Update-MainLayout
}

function Set-BusyState {
    param([bool]$Busy)
    $script:isBusy = $Busy
    foreach ($button in @($installButton, $uninstallButton, $diagnosticButton, $updateButton, $restorePointsButton)) {
        $button.Enabled = -not $Busy
    }
    if (-not $Busy -and $null -ne $script:updateAsyncResult) { $updateButton.Enabled = $false }
    $form.UseWaitCursor = $Busy
    [System.Windows.Forms.Application]::DoEvents()
}

function Write-ManagerLog {
    param([string]$Message)
    $entry = "$((Get-Date).ToString('HH:mm:ss'))  $Message"
    if ([string]::IsNullOrWhiteSpace($logBox.Text)) {
        $logBox.Text = $entry
    } else {
        $logBox.AppendText("`r`n$entry")
    }
    $logBox.SelectionStart = $logBox.TextLength
    $logBox.ScrollToCaret()
    if (-not [string]::IsNullOrWhiteSpace([string]$script:resolvedUserRoot)) {
        Write-BeamFGDiagnosticLog -UserRoot $script:resolvedUserRoot -Message $Message | Out-Null
    }
}

function Show-UninstallOptionsDialog {
    $dialog = New-BeamFGDialog -Title 'Beam-FG removal' -Width 440 -Height 140 -Colors $colors
    $dialog.KeyPreview = $true

    $heading = New-Object System.Windows.Forms.Label
    $heading.Text = 'Choose an action'
    $heading.Font = New-Object System.Drawing.Font('Segoe UI Semibold', 12)
    $heading.Location = New-Object System.Drawing.Point(18, 16)
    $heading.AutoSize = $true
    $dialog.Controls.Add($heading)

    $uninstallChoiceButton = New-BeamFGButton -Text 'Uninstall' -X 18 -Y 50 -Width 404 -Height 32 -Colors $colors -Style Danger
    $dialog.Controls.Add($uninstallChoiceButton)

    $reinstallChoiceButton = New-BeamFGButton -Text 'Reinstall after BeamNG update' -X 18 -Y 90 -Width 404 -Height 32 -Colors $colors
    $dialog.Controls.Add($reinstallChoiceButton)

    $dialog.Tag = $null
    $uninstallChoiceButton.Add_Click({
        $dialog.Tag = 'Uninstall'
        $dialog.Close()
    })
    $reinstallChoiceButton.Add_Click({
        $dialog.Tag = 'ReinstallAfterUpdate'
        $dialog.Close()
    })
    $dialog.Add_KeyDown({
        if ($_.KeyCode -eq [System.Windows.Forms.Keys]::Escape) { $dialog.Close() }
    })

    [void]$dialog.ShowDialog($form)
    return [string]$dialog.Tag
}

function Show-DiagnosticsDialog {
    $dialog = New-BeamFGDialog -Title 'Beam-FG Diagnostics' -Width 580 -Height 390 -Colors $colors

    $heading = New-Object System.Windows.Forms.Label
    $heading.Text = 'Installation diagnostics'
    $heading.Font = New-Object System.Drawing.Font('Segoe UI Semibold', 13)
    $heading.Location = New-Object System.Drawing.Point(16, 14)
    $heading.AutoSize = $true
    $dialog.Controls.Add($heading)

    $advancedCheck = New-Object System.Windows.Forms.CheckBox
    $advancedCheck.Text = 'Enable advanced diagnostic logging'
    $advancedCheck.Location = New-Object System.Drawing.Point(16, 46)
    $advancedCheck.Size = New-Object System.Drawing.Size(330, 28)
    $advancedCheck.ForeColor = $colors.Text
    $advancedCheck.Checked = [bool](Get-BeamFGManagerSettings -UserRoot $script:resolvedUserRoot).advancedDiagnostics
    $dialog.Controls.Add($advancedCheck)

    $advancedInfo = New-Object System.Windows.Forms.Label
    $advancedInfo.Text = 'Enables verbose manager and native renderer logs (LogLevel=1). Restart BeamNG after changing this option.'
    $advancedInfo.Location = New-Object System.Drawing.Point(35, 73)
    $advancedInfo.Size = New-Object System.Drawing.Size(525, 34)
    $advancedInfo.ForeColor = $colors.Muted
    $dialog.Controls.Add($advancedInfo)

    $resultBox = New-Object System.Windows.Forms.TextBox
    $resultBox.Location = New-Object System.Drawing.Point(16, 112)
    $resultBox.Size = New-Object System.Drawing.Size(548, 210)
    $resultBox.Anchor = 'Top,Bottom,Left,Right'
    $resultBox.Multiline = $true
    $resultBox.ReadOnly = $true
    $resultBox.ScrollBars = 'Vertical'
    $resultBox.BackColor = [System.Drawing.SystemColors]::Window
    $resultBox.ForeColor = $colors.Text
    $resultBox.BorderStyle = 'FixedSingle'
    $resultBox.Font = New-Object System.Drawing.Font('Consolas', 9.5)
    $dialog.Controls.Add($resultBox)

    $scanButton = New-BeamFGButton -Text 'Run scan' -X 16 -Y 338 -Width 110 -Height 34 -Colors $colors -Anchor 'Bottom,Left'
    $exportButton = New-BeamFGButton -Text 'Export diagnostic bundle' -X 240 -Y 338 -Width 180 -Height 34 -Colors $colors -Style Accent -Anchor 'Bottom,Right'
    $closeButton = New-BeamFGButton -Text 'Close' -X 430 -Y 338 -Width 134 -Height 34 -Colors $colors -Anchor 'Bottom,Right' -DialogResult Cancel
    $dialog.CancelButton = $closeButton
    $dialog.Controls.AddRange(@($scanButton, $exportButton, $closeButton))

    $runScan = {
        try {
            $status = Get-BeamFGStatus -GameRoot $script:resolvedGameRoot -LauncherIni $LauncherIni
            $environment = Get-BeamFGEnvironmentDiagnostics -GameRoot $script:resolvedGameRoot
            $summary = Get-BeamFGDiagnosticSummary -Status $status -Environment $environment
            $lines = [System.Collections.Generic.List[string]]::new()
            $lines.Add("Status: $($summary.health)")
            $lines.Add("Beam-FG: v$($summary.version)")
            if (-not [string]::IsNullOrWhiteSpace([string]$summary.profile)) { $lines.Add("Profile: $($summary.profile)") }
            $lines.Add("Advanced logging: $(if ($advancedCheck.Checked) { 'Enabled' } else { 'Disabled' })")
            $lines.Add("Windows build: $($environment.osBuild)")
            $lines.Add("HAGS: $($environment.hagsStatus)")
            foreach ($gpuEntry in @($environment.gpus)) {
                $lines.Add("GPU: $($gpuEntry.name) ($($gpuEntry.adapterRamGB) GB VRAM, driver $($gpuEntry.driverVersion))")
            }
            $lines.Add('')
            if (@($summary.issues).Count -eq 0) {
                $lines.Add('No issue was detected by the standard integrity checks.')
            } else {
                $lines.Add('Findings:')
                foreach ($issue in @($summary.issues)) { $lines.Add("- $issue") }
            }
            if (@($summary.warnings).Count -gt 0) {
                $lines.Add('')
                $lines.Add('Warnings:')
                foreach ($warning in @($summary.warnings)) { $lines.Add("- $warning") }
            }
            $resultBox.Lines = $lines.ToArray()
            Write-ManagerLog -Message "Diagnostics scan: $($summary.health)."
        } catch {
            $resultBox.Text = "Diagnostic scan failed.`r`n`r`n$($_.Exception.Message)"
            Write-ManagerLog -Message "Diagnostics error: $($_.Exception.Message)"
        }
    }

    $advancedCheck.Add_CheckedChanged({
        try {
            Set-BeamFGAdvancedDiagnostics -UserRoot $script:resolvedUserRoot -Enabled ([bool]$advancedCheck.Checked) | Out-Null
            Set-BeamFGNativeDiagnosticLogging -GameRoot $script:resolvedGameRoot -Enabled ([bool]$advancedCheck.Checked) | Out-Null
            $state = if ($advancedCheck.Checked) { 'enabled' } else { 'disabled' }
            Write-BeamFGDiagnosticLog -UserRoot $script:resolvedUserRoot -Message "Advanced diagnostic logging $state by the user." -Force | Out-Null
            Write-ManagerLog -Message "Advanced diagnostic logging $state."
            & $runScan
        } catch {
            [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Unable to change diagnostic mode', 'OK', 'Error') | Out-Null
        }
    })
    $scanButton.Add_Click({ & $runScan })
    $exportButton.Add_Click({
        $answer = [System.Windows.Forms.MessageBox]::Show(
            'User profile paths are automatically redacted in the exported bundle, though it still contains GPU information, installation state, and recent BeamNG or Beam-FG log excerpts. Review it before sharing. Continue?',
            'Export diagnostic bundle', 'YesNo', 'Warning')
        if ($answer -ne 'Yes') { return }
        try {
            $exportButton.Enabled = $false
            $exportButton.Text = 'Exporting…'
            [System.Windows.Forms.Application]::DoEvents()
            $status = Get-BeamFGStatus -GameRoot $script:resolvedGameRoot -LauncherIni $LauncherIni
            $bundle = Export-BeamFGDiagnosticBundle -PackageRoot (Split-Path -Parent $PSScriptRoot) -GameRoot $script:resolvedGameRoot -UserRoot $script:resolvedUserRoot -Status $status
            Write-ManagerLog -Message "Diagnostic bundle created: $($bundle.path)"
            [System.Windows.Forms.MessageBox]::Show("Diagnostic bundle created.`r`n`r`n$($bundle.path)", 'Export complete', 'OK', 'Information') | Out-Null
        } catch {
            Write-ManagerLog -Message "Diagnostic export failed: $($_.Exception.Message)"
            [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Diagnostic export failed', 'OK', 'Error') | Out-Null
        } finally {
            $exportButton.Enabled = $true
            $exportButton.Text = 'Export diagnostic bundle'
        }
    })

    & $runScan
    [void]$dialog.ShowDialog($form)
}

function Show-RestorePointsDialog {
    $dialog = New-BeamFGDialog -Title 'Beam-FG Restore Points' -Width 620 -Height 350 -Colors $colors

    $intro = New-Object System.Windows.Forms.Label
    $intro.Text = 'Automatic points are created before install, reinstall, update, uninstall, and restore. The five newest automatic points are kept; manual points are kept until you delete them.'
    $intro.Location = New-Object System.Drawing.Point(16, 12)
    $intro.Size = New-Object System.Drawing.Size(588, 36)
    $intro.ForeColor = $colors.Muted
    $dialog.Controls.Add($intro)

    $list = New-Object System.Windows.Forms.ListView
    $list.Location = New-Object System.Drawing.Point(16, 54)
    $list.Size = New-Object System.Drawing.Size(588, 225)
    $list.Anchor = 'Top,Bottom,Left,Right'
    $list.View = 'Details'
    $list.FullRowSelect = $true
    $list.MultiSelect = $false
    $list.HideSelection = $false
    $list.BackColor = $colors.Panel
    $list.ForeColor = $colors.Text
    $list.BorderStyle = 'FixedSingle'
    [void]$list.Columns.Add('Created', 120)
    [void]$list.Columns.Add('Restore point', 185)
    [void]$list.Columns.Add('Version', 75)
    [void]$list.Columns.Add('Type', 78)
    [void]$list.Columns.Add('Size', 80)
    $dialog.Controls.Add($list)

    $createButton = New-BeamFGButton -Text 'Create manual point' -X 16 -Y 295 -Width 150 -Height 34 -Colors $colors -Anchor 'Bottom,Left'
    $restoreButton = New-BeamFGButton -Text 'Restore selected' -X 302 -Y 295 -Width 125 -Height 34 -Colors $colors -Style Accent -Anchor 'Bottom,Right'
    $deleteButton = New-BeamFGButton -Text 'Delete' -X 435 -Y 295 -Width 75 -Height 34 -Colors $colors -Style Danger -Anchor 'Bottom,Right'
    $closeButton = New-BeamFGButton -Text 'Close' -X 518 -Y 295 -Width 86 -Height 34 -Colors $colors -Anchor 'Bottom,Right' -DialogResult Cancel
    $dialog.CancelButton = $closeButton
    $dialog.Controls.AddRange(@($createButton, $restoreButton, $deleteButton, $closeButton))

    $refreshList = {
        $list.Items.Clear()
        foreach ($point in @(Get-BeamFGRestorePoints -UserRoot $script:resolvedUserRoot)) {
            $item = New-Object System.Windows.Forms.ListViewItem(([datetime]$point.createdAt).ToLocalTime().ToString('yyyy-MM-dd HH:mm'))
            [void]$item.SubItems.Add([string]$point.label)
            [void]$item.SubItems.Add(('v' + [string]$point.version))
            $typeText = if ([string]$point.kind -eq 'manual') { 'Manual' } else { 'Automatic' }
            [void]$item.SubItems.Add($typeText)
            [void]$item.SubItems.Add(('{0:N1} MB' -f ([long]$point.sizeBytes / 1MB)))
            $item.Tag = $point
            [void]$list.Items.Add($item)
        }
        $hasSelection = $list.SelectedItems.Count -eq 1
        $restoreButton.Enabled = $hasSelection
        $deleteButton.Enabled = $hasSelection
    }
    $list.Add_SelectedIndexChanged({
        $hasSelection = $list.SelectedItems.Count -eq 1
        $restoreButton.Enabled = $hasSelection
        $deleteButton.Enabled = $hasSelection
    })
    $createButton.Add_Click({
        try {
            $createButton.Enabled = $false
            New-BeamFGRestorePoint -UserRoot $script:resolvedUserRoot -Reason 'manual' -GameRoot $script:resolvedGameRoot -LauncherIni $LauncherIni | Out-Null
            Write-ManagerLog -Message 'Manual restore point created.'
            & $refreshList
        } catch {
            [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Unable to create restore point', 'OK', 'Error') | Out-Null
        } finally { $createButton.Enabled = $true }
    })
    $deleteButton.Add_Click({
        if ($list.SelectedItems.Count -ne 1) { return }
        $point = $list.SelectedItems[0].Tag
        $answer = [System.Windows.Forms.MessageBox]::Show("Delete '$($point.label)' permanently?", 'Delete restore point', 'YesNo', 'Warning')
        if ($answer -ne 'Yes') { return }
        try {
            Remove-BeamFGRestorePoint -UserRoot $script:resolvedUserRoot -Id ([string]$point.id)
            Write-ManagerLog -Message "Deleted restore point: $($point.label)."
            & $refreshList
        } catch {
            [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Unable to delete restore point', 'OK', 'Error') | Out-Null
        }
    })
    $restoreButton.Add_Click({
        if ($list.SelectedItems.Count -ne 1) { return }
        $point = $list.SelectedItems[0].Tag
        $answer = [System.Windows.Forms.MessageBox]::Show(
            "Restore Beam-FG v$($point.version) from '$($point.label)'?`r`n`r`nThe current state will be saved automatically before anything changes.",
            'Restore Beam-FG', 'YesNo', 'Question')
        if ($answer -ne 'Yes') { return }
        try {
            Start-BeamFGRestore -RestorePoint $point -PackageRoot (Split-Path -Parent $PSScriptRoot) -GameRoot $script:resolvedGameRoot -UserRoot $script:resolvedUserRoot -LauncherIni $LauncherIni -ManagerProcessId $PID | Out-Null
            Write-ManagerLog -Message "Restore prepared for v$($point.version). Closing the manager…"
            $dialog.Close()
            $form.Close()
        } catch {
            [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Unable to start restore', 'OK', 'Error') | Out-Null
        }
    })

    & $refreshList
    [void]$dialog.ShowDialog($form)
}

$updateTimer = New-Object System.Windows.Forms.Timer
$updateTimer.Interval = 350

function Clear-UpdateAsyncState {
    if ($null -ne $script:updatePowerShell) {
        try { $script:updatePowerShell.Stop() } catch {}
        try { $script:updatePowerShell.Dispose() } catch {}
        $script:updatePowerShell = $null
    }
    if ($null -ne $script:updateRunspace) {
        try { $script:updateRunspace.Close() } catch {}
        try { $script:updateRunspace.Dispose() } catch {}
        $script:updateRunspace = $null
    }
    $script:updateAsyncResult = $null
}

function Complete-UpdateCheck {
    $updateTimer.Stop()
    try {
        $output = $script:updatePowerShell.EndInvoke($script:updateAsyncResult)
        $raw = ($output | Out-String).Trim()
        $updateCheckResult = $raw | ConvertFrom-Json
        if (-not [bool]$updateCheckResult.success) { throw [string]$updateCheckResult.error }
        $script:updateInfo = $updateCheckResult.data
        if ([bool]$script:updateInfo.UpdateAvailable) {
            Set-UpdateButtonState -Text "Update to v$($script:updateInfo.LatestVersion)" -UpdateAvailable $true
            Write-ManagerLog -Message "Update available: v$($script:updateInfo.LatestVersion)."
        } else {
            Set-UpdateButtonState -Text 'Up to date - check again'
            Write-ManagerLog -Message 'Update check: Beam-FG is up to date.'
            if ($script:updateCheckWasManual) {
                [System.Windows.Forms.MessageBox]::Show('You already have the latest compatible Beam-FG release.', 'Beam-FG is up to date', 'OK', 'Information') | Out-Null
            }
        }
    } catch {
        $script:updateInfo = $null
        Set-UpdateButtonState -Text 'Check for updates'
        Write-ManagerLog -Message "Update check unavailable: $($_.Exception.Message)"
        if ($script:updateCheckWasManual) {
            [System.Windows.Forms.MessageBox]::Show("Beam-FG could not check GitHub Releases.`r`n`r`n$($_.Exception.Message)", 'Update check unavailable', 'OK', 'Warning') | Out-Null
        }
    } finally {
        Clear-UpdateAsyncState
        $updateButton.Enabled = $true
        $script:updateCheckWasManual = $false
    }
}

function Start-UpdateCheck {
    param([bool]$Manual = $false)
    if ($null -ne $script:updateAsyncResult) { return }
    $script:updateCheckWasManual = $Manual
    Set-UpdateButtonState -Text 'Checking for updates…' -Enabled $false
    $currentVersion = Get-BeamFGVersion
    $includePrerelease = $false
    $modulePath = Join-Path $PSScriptRoot 'Beam-FG.Update.psm1'
    try {
        $script:updateRunspace = [runspacefactory]::CreateRunspace()
        $script:updateRunspace.Open()
        $script:updatePowerShell = [powershell]::Create()
        $script:updatePowerShell.Runspace = $script:updateRunspace
        [void]$script:updatePowerShell.AddScript({
            param($ModulePath, $Version, $Prerelease)
            try {
                Import-Module $ModulePath -Force
                $updateInfo = Get-BeamFGUpdateInfo -CurrentVersion $Version -IncludePrerelease ([bool]$Prerelease)
                [pscustomobject]@{ success = $true; data = $updateInfo; error = $null } | ConvertTo-Json -Depth 12 -Compress
            } catch {
                [pscustomobject]@{ success = $false; data = $null; error = $_.Exception.Message } | ConvertTo-Json -Depth 4 -Compress
            }
        }).AddArgument($modulePath).AddArgument($currentVersion).AddArgument($includePrerelease)
        $script:updateAsyncResult = $script:updatePowerShell.BeginInvoke()
        $updateTimer.Start()
    } catch {
        Clear-UpdateAsyncState
        Set-UpdateButtonState -Text 'Check for updates' -Enabled $true
        Write-ManagerLog -Message "Update check unavailable: $($_.Exception.Message)"
        $script:updateCheckWasManual = $false
    }
}

$updateTimer.Add_Tick({
    if ($null -ne $script:updateAsyncResult -and $script:updateAsyncResult.IsCompleted) {
        Complete-UpdateCheck
    }
})

function Refresh-ManagerStatus {
    try {
        $script:resolvedGameRoot = Resolve-BeamNGGameRoot -GameRoot $GameRoot
        $script:resolvedUserRoot = Resolve-BeamNGUserRoot -LauncherIni $LauncherIni
        $status = Get-BeamFGStatus -GameRoot $script:resolvedGameRoot -LauncherIni $LauncherIni
        $statusText.Text = Format-StatusText -Status $status
        Update-MainLayout
        $diagnosticButton.Enabled = $true
        $restorePointsButton.Enabled = $true
        if (-not [bool]$status.installed) {
            $hasResidue = ($status.PSObject.Properties.Name -contains 'hasResidue') -and [bool]$status.hasResidue
            $script:hasResidualOnly = $hasResidue
            $statusDot.ForeColor = if ($hasResidue) { $colors.Warning } else { $colors.Muted }
            $installButton.Enabled = $true
            $uninstallButton.Enabled = $hasResidue
        } elseif ([bool]$status.healthy) {
            $script:hasResidualOnly = $false
            $statusDot.ForeColor = $colors.Success
            $installButton.Enabled = $false
            $uninstallButton.Enabled = $true
        } else {
            $script:hasResidualOnly = $false
            $statusDot.ForeColor = $colors.Warning
            $installButton.Enabled = $false
            $uninstallButton.Enabled = $true
        }
        return $status
    } catch {
        $statusText.Text = "Invalid configuration`r`n$($_.Exception.Message)"
        Update-MainLayout
        $statusDot.ForeColor = $colors.Danger
        $installButton.Enabled = $false
        $uninstallButton.Enabled = $false
        $diagnosticButton.Enabled = $false
        $restorePointsButton.Enabled = $false
        Write-ManagerLog -Message $_.Exception.Message
        return $null
    }
}

$installButton.Add_Click({
    try {
        Set-BusyState -Busy $true
        $detected = Get-BeamFGProfile -Profile $Profile
        $answer = [System.Windows.Forms.MessageBox]::Show(
            "GPU: $($detected.Gpu)`r`nProfile: $($detected.Profile)`r`n`r`nBeam-FG will verify its package, back up user overrides, and install the graphics layer. Installation stops if another graphics proxy is present. Continue?",
            'Install Beam-FG', 'YesNo', 'Question')
        if ($answer -ne 'Yes') { return }
        Write-ManagerLog -Message 'Installing…'
        $installationState = Install-BeamFG -GameRoot $script:resolvedGameRoot -LauncherIni $LauncherIni -Profile $Profile
        Sync-NativeDiagnosticPreference -InstallationState $installationState
        Write-ManagerLog -Message "Installation complete: $($installationState.profile)."
        [System.Windows.Forms.MessageBox]::Show("Beam-FG is installed with Frame Generation disabled. Start BeamNG, select a supported upscaler, then enable Frame Generation in the graphics settings.`r`n`r`nImportant for NVIDIA GPUs: Make sure Smooth Motion is turned OFF in the NVIDIA App (both Global and BeamNG.drive profiles) to avoid severe VRAM leaks and visual artifacts.", 'Installation complete', 'OK', 'Information') | Out-Null
    } catch {
        Write-ManagerLog -Message "Error: $($_.Exception.Message)"
        [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Installation failed', 'OK', 'Error') | Out-Null
    } finally {
        Set-BusyState -Busy $false
        Refresh-ManagerStatus | Out-Null
    }
})

function Invoke-ReinstallAfterBeamNGUpdate {
    try {
        Set-BusyState -Busy $true
        Write-ManagerLog -Message 'Reinstalling from the current BeamNG files…'
        $installationState = Reinstall-BeamFG -GameRoot $script:resolvedGameRoot -LauncherIni $LauncherIni
        Sync-NativeDiagnosticPreference -InstallationState $installationState
        Write-ManagerLog -Message 'Reinstallation complete.'
        [System.Windows.Forms.MessageBox]::Show('Beam-FG has been rebuilt from the current BeamNG files. Your Frame Generation settings were preserved.', 'Reinstallation complete', 'OK', 'Information') | Out-Null
    } catch {
        Write-ManagerLog -Message "Error: $($_.Exception.Message)"
        [System.Windows.Forms.MessageBox]::Show("Beam-FG could not be reinstalled. The previous integration was removed before the compatibility check, so BeamNG has been left without Beam-FG when rollback was possible.`r`n`r`n$($_.Exception.Message)", 'Reinstallation failed', 'OK', 'Error') | Out-Null
    } finally {
        Set-BusyState -Busy $false
        Refresh-ManagerStatus | Out-Null
    }
}

function Invoke-BeamFGUninstall {
    try {
        Set-BusyState -Busy $true
        Write-ManagerLog -Message 'Restoring original files…'
        $uninstallSummary = Uninstall-BeamFG -GameRoot $script:resolvedGameRoot -LauncherIni $LauncherIni
        $backupKept = Get-UninstallBackupPath -Summary $uninstallSummary
        $backupDetails = if ([string]::IsNullOrWhiteSpace($backupKept)) { '' } else { " Backup: $backupKept" }
        Write-ManagerLog -Message "Uninstall complete.$backupDetails"
        $isResidual = ($uninstallSummary.PSObject.Properties.Name -contains 'residualCleanup') -and [bool]$uninstallSummary.residualCleanup
        $message = if ($isResidual) {
            'Leftover Beam-FG files and menu settings have been removed.'
        } else {
            'Beam-FG has been uninstalled. Files changed outside Beam-FG were preserved and recovery copies were kept.'
        }
        [System.Windows.Forms.MessageBox]::Show($message, 'Uninstall complete', 'OK', 'Information') | Out-Null
    } catch {
        Write-ManagerLog -Message "Error: $($_.Exception.Message)"
        [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Uninstall failed', 'OK', 'Error') | Out-Null
    } finally {
        Set-BusyState -Busy $false
        Refresh-ManagerStatus | Out-Null
    }
}

$uninstallButton.Add_Click({
    if ($script:hasResidualOnly) {
        Invoke-BeamFGUninstall
        return
    }
    switch (Show-UninstallOptionsDialog) {
        'Uninstall' { Invoke-BeamFGUninstall }
        'ReinstallAfterUpdate' { Invoke-ReinstallAfterBeamNGUpdate }
    }
})

$diagnosticButton.Add_Click({
    try {
        if ($null -eq $script:resolvedGameRoot -or $null -eq $script:resolvedUserRoot) { Refresh-ManagerStatus | Out-Null }
        Show-DiagnosticsDialog
    } catch {
        Write-ManagerLog -Message "Diagnostics error: $($_.Exception.Message)"
        [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Diagnostics unavailable', 'OK', 'Error') | Out-Null
    }
})

$restorePointsButton.Add_Click({
    try {
        if ($null -eq $script:resolvedGameRoot -or $null -eq $script:resolvedUserRoot) {
            Refresh-ManagerStatus | Out-Null
        }
        Show-RestorePointsDialog
    } catch {
        Write-ManagerLog -Message "Restore-points error: $($_.Exception.Message)"
        [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Restore points unavailable', 'OK', 'Error') | Out-Null
    }
})

$detailsButton.Add_Click({ Set-DetailsExpanded -Expanded (-not $script:detailsExpanded) })

$updateButton.Add_Click({
    if ($null -eq $script:updateInfo -or -not [bool]$script:updateInfo.UpdateAvailable) {
        Start-UpdateCheck -Manual $true
        return
    }
    $answer = [System.Windows.Forms.MessageBox]::Show(
        "Beam-FG v$($script:updateInfo.LatestVersion) is available.`r`n`r`nThe manager will download and verify the official release, preserve your Frame Generation settings, and restart after the update.`r`n`r`nContinue?",
        'Update Beam-FG', 'YesNo', 'Question')
    if ($answer -ne 'Yes') { return }
    $launched = $false
    try {
        Set-BusyState -Busy $true
        Set-UpdateButtonState -Text 'Downloading and verifying…' -Enabled $false
        Write-ManagerLog -Message "Downloading Beam-FG v$($script:updateInfo.LatestVersion)…"
        [System.Windows.Forms.Application]::DoEvents()
        if ($null -eq $script:resolvedGameRoot -or $null -eq $script:resolvedUserRoot) {
            Refresh-ManagerStatus | Out-Null
        }
        Start-BeamFGUpdate -UpdateInfo $script:updateInfo -PackageRoot (Split-Path -Parent $PSScriptRoot) -GameRoot $script:resolvedGameRoot -UserRoot $script:resolvedUserRoot -LauncherIni $LauncherIni -ManagerProcessId $PID | Out-Null
        $launched = $true
        Write-ManagerLog -Message 'The verified updater is ready. Closing the manager…'
        $form.Close()
    } catch {
        Write-ManagerLog -Message "Update failed before installation: $($_.Exception.Message)"
        [System.Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Unable to start the update', 'OK', 'Error') | Out-Null
    } finally {
        if (-not $launched) {
            Set-BusyState -Busy $false
            Refresh-ManagerStatus | Out-Null
            if ($null -ne $script:updateInfo -and [bool]$script:updateInfo.UpdateAvailable) {
                Set-UpdateButtonState -Text "Update to v$($script:updateInfo.LatestVersion)" -UpdateAvailable $true
            }
        }
    }
})

$form.Add_FormClosing({
    if ($script:isBusy) {
        $_.Cancel = $true
    }
})

$form.Add_Shown({
    Write-ManagerLog -Message 'Manager ready.'
    Refresh-ManagerStatus | Out-Null
    Start-UpdateCheck -Manual $false
})
$form.Add_FormClosed({
    $updateTimer.Stop()
    Clear-UpdateAsyncState
})
[void]$form.ShowDialog()

