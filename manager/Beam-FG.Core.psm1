Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:ProductName = 'Beam-FG'
$script:LegacyProductName = 'FrameGenNG'
$script:StateFileName = 'install-state.json'
$script:SettingsEnabledKey = 'BeamNGFrameGenerationEnabled'
$script:SettingsMultiplierKey = 'BeamNGFrameGenerationMultiplier'
$script:SettingsFramePacerEnabledKey = 'BeamNGFramePacerEnabled'
$script:SettingsFramePacerTargetFpsKey = 'BeamNGFramePacerTargetFps'
$script:RestorePointSchemaVersion = 1
$script:AutomaticRestorePointLimit = 5
$script:ManualRestorePointLimit = 10
$script:TechnicalBackupLimit = 2
$script:RecoveryArtifactLimit = 3

. (Join-Path $PSScriptRoot 'Core\Beam-FG.Json.ps1')

function Get-BeamFGPackageRoot {
    return [System.IO.Path]::GetFullPath((Split-Path -Parent $PSScriptRoot))
}

function Get-BeamFGVersion {
    $versionPath = Join-Path (Get-BeamFGPackageRoot) 'VERSION'
    if (-not (Test-Path -LiteralPath $versionPath -PathType Leaf)) {
        throw "VERSION file not found: $versionPath"
    }
    return (Get-Content -LiteralPath $versionPath -Raw).Trim()
}

function Assert-BeamNGClosed {
    if ($null -ne (Get-Process -Name 'BeamNG.drive.x64' -ErrorAction SilentlyContinue)) {
        throw 'BeamNG.drive is running. Close the game completely before continuing.'
    }
}

function Test-BeamNGGameRoot {
    param([Parameter(Mandatory)][string]$Path)
    $fullPath = [System.IO.Path]::GetFullPath($Path).TrimEnd('\')
    return Test-Path -LiteralPath (Join-Path $fullPath 'Bin64\BeamNG.drive.x64.exe') -PathType Leaf
}

function Resolve-BeamNGGameRoot {
    param([string]$GameRoot)

    if (-not [string]::IsNullOrWhiteSpace($GameRoot)) {
        $candidate = [System.IO.Path]::GetFullPath($GameRoot).TrimEnd('\')
    } else {
        $candidate = [System.IO.Path]::GetFullPath((Split-Path -Parent (Get-BeamFGPackageRoot))).TrimEnd('\')
    }

    if (-not (Test-BeamNGGameRoot -Path $candidate)) {
        throw @"
Beam-FG must be placed directly in the BeamNG.drive root folder.
Expected folder: <BeamNG.drive>\Beam-FG
Checked folder: $candidate
Expected executable: Bin64\BeamNG.drive.x64.exe
"@
    }
    return $candidate
}

function Resolve-BeamNGUserRoot {
    param([string]$LauncherIni)

    if ([string]::IsNullOrWhiteSpace($LauncherIni)) {
        $localAppData = [Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
        $LauncherIni = Join-Path $localAppData 'BeamNG\BeamNG.drive.ini'
    }
    if (-not (Test-Path -LiteralPath $LauncherIni -PathType Leaf)) {
        throw "BeamNG configuration not found: $LauncherIni. Run the BeamNG launcher at least once."
    }

    $configuredUserFolder = $null
    foreach ($line in Get-Content -LiteralPath $LauncherIni) {
        if ($line -match '^\s*userFolder\s*=\s*(.*?)\s*$') {
            $configuredUserFolder = $Matches[1].Trim().Trim('"')
            break
        }
    }

    $launcherRoot = Split-Path -Parent $LauncherIni
    if ([string]::IsNullOrWhiteSpace($configuredUserFolder)) {
        $base = Join-Path $launcherRoot 'BeamNG.drive\current'
    } else {
        $base = [Environment]::ExpandEnvironmentVariables($configuredUserFolder)
        if (-not [System.IO.Path]::IsPathRooted($base)) {
            $base = Join-Path $launcherRoot $base
        }
    }
    $base = [System.IO.Path]::GetFullPath($base).TrimEnd('\')

    $directSettings = Join-Path $base 'settings\settings.json'
    $currentRoot = Join-Path $base 'current'
    $currentSettings = Join-Path $currentRoot 'settings\settings.json'
    if (Test-Path -LiteralPath $directSettings -PathType Leaf) {
        return $base
    }
    if (Test-Path -LiteralPath $currentSettings -PathType Leaf) {
        return [System.IO.Path]::GetFullPath($currentRoot).TrimEnd('\')
    }
    throw "Invalid BeamNG user folder. No settings.json was found under $base or $currentRoot"
}

function Get-BeamFGGameLanguage {
    param([Parameter(Mandatory)][string]$UserRoot)

    $settingsPath = Join-Path $UserRoot 'settings\cloud\settings.json'
    if (Test-Path -LiteralPath $settingsPath -PathType Leaf) {
        try {
            $settings = ConvertFrom-BeamFGJsonFile -Path $settingsPath
            if (Test-BeamFGJsonProperty -Object $settings -Name 'userLanguage') {
                $language = ([string](Get-BeamFGJsonProperty -Object $settings -Name 'userLanguage')).Trim().ToLowerInvariant()
                if ($language -match '^(fr|de|es|it|pt|pl|ru|zh|ja|ko)(?:[_-]|$)') { return $Matches[1] }
            }
        } catch {
            # Invalid or unavailable language settings must never block installation.
        }
    }
    return 'en'
}

function Get-BeamFGGameStrings {
    param([Parameter(Mandatory)][string]$UserRoot)

    $strings = @{
        en = @{
            Heading = 'Frame Generation'
            Enabled = 'Enable Frame Generation'
            EnabledTooltip = 'Inserts generated frames between frames rendered by the game.'
            Multiplier = 'Multiplier'
            MultiplierTooltip = '2× is recommended for the best balance of smoothness and stability.'
            Recommended = '2× — Recommended'
            FramePacerEnabled = 'Frame Pacer (Base FPS Limit)'
            FramePacerEnabledTooltip = "Caps ungenerated (base) game frames with a precision frame pacer for flat frame times. Frame Generation multiplies displayed FPS on top. Disable BeamNG's built-in FPS Limiter for best results."
            FramePacerTargetFps = 'Target Base FPS'
            FramePacerTargetFpsTooltip = 'Target ungenerated (base) FPS before Frame Generation (e.g. 60 base FPS = 120 displayed at 2×, 180 at 3×).'
        }
        fr = @{
            Heading = "Génération d’images"
            Enabled = "Activer la génération d’images"
            EnabledTooltip = "Insère des images générées entre les images rendues par le jeu."
            Multiplier = "Multiplicateur"
            MultiplierTooltip = "2× est recommandé pour le meilleur équilibre entre fluidité et stabilité."
            Recommended = "2× — Recommandé"
            FramePacerEnabled = 'Frame Pacer (limite FPS de base)'
            FramePacerEnabledTooltip = "Limite les images non générées (FPS de base) avec un frame pacer de précision pour des temps d’image stables. La génération d’images multiplie ensuite les FPS affichés."
            FramePacerTargetFps = 'FPS de base cibles'
            FramePacerTargetFpsTooltip = "FPS non générés (de base) ciblés avant la génération d’images (ex. 60 FPS de base = 120 affichés en 2×, 180 en 3×)."
        }
        de = @{
            Heading = 'Frame-Generierung'
            Enabled = 'Frame-Generierung aktivieren'
            EnabledTooltip = 'Fügt generierte Bilder zwischen den vom Spiel gerenderten Bildern ein.'
            Multiplier = 'Multiplikator'
            MultiplierTooltip = '2× wird für das beste Verhältnis aus Flüssigkeit und Stabilität empfohlen.'
            Recommended = '2× — Empfohlen'
            FramePacerEnabled = 'Frame Pacer (Basis-FPS-Limit)'
            FramePacerEnabledTooltip = 'Begrenzt ungenerierte (Basis-)Spielebilder präzise für gleichmäßige Frametimes. Frame-Generierung multipliziert die angezeigten FPS darauf aufbauend.'
            FramePacerTargetFps = 'Ziel-Basis-FPS'
            FramePacerTargetFpsTooltip = 'Ungenerierte Ziel-FPS vor der Frame-Generierung (z. B. 60 Basis-FPS = 120 angezeigt bei 2×, 180 bei 3×).'
        }
        es = @{
            Heading = 'Generación de fotogramas'
            Enabled = 'Activar generación de fotogramas'
            EnabledTooltip = 'Inserta fotogramas generados entre los fotogramas renderizados por el juego.'
            Multiplier = 'Multiplicador'
            MultiplierTooltip = 'Se recomienda 2× para obtener el mejor equilibrio entre fluidez y estabilidad.'
            Recommended = '2× — Recomendado'
            FramePacerEnabled = 'Frame Pacer (límite de FPS base)'
            FramePacerEnabledTooltip = 'Limita los fotogramas no generados (base) con un limitador de alta precisión para tiempos de fotograma uniformes. La generación de fotogramas multiplica los FPS mostrados encima.'
            FramePacerTargetFps = 'FPS base objetivo'
            FramePacerTargetFpsTooltip = 'FPS no generados (base) objetivo antes de la generación de fotogramas (ej. 60 FPS base = 120 mostrados a 2×, 180 a 3×).'
        }
        it = @{
            Heading = 'Generazione fotogrammi'
            Enabled = 'Attiva generazione fotogrammi'
            EnabledTooltip = 'Inserisce fotogrammi generati tra quelli renderizzati dal gioco.'
            Multiplier = 'Moltiplicatore'
            MultiplierTooltip = '2× è consigliato per il miglior equilibrio tra fluidità e stabilità.'
            Recommended = '2× — Consigliato'
            FramePacerEnabled = 'Frame Pacer (limite FPS base)'
            FramePacerEnabledTooltip = 'Limita i fotogrammi non generati (base) con alta precisione per frame time costanti. La generazione fotogrammi moltiplica gli FPS visualizzati.'
            FramePacerTargetFps = 'FPS base target'
            FramePacerTargetFpsTooltip = 'FPS non generati (base) desiderati prima della generazione fotogrammi (es. 60 FPS base = 120 visualizzati a 2×, 180 a 3×).'
        }
        pt = @{
            Heading = 'Geração de quadros'
            Enabled = 'Ativar geração de quadros'
            EnabledTooltip = 'Insere quadros gerados entre os quadros renderizados pelo jogo.'
            Multiplier = 'Multiplicador'
            MultiplierTooltip = '2× é recomendado para o melhor equilíbrio entre fluidez e estabilidade.'
            Recommended = '2× — Recomendado'
            FramePacerEnabled = 'Frame Pacer (limite de FPS base)'
            FramePacerEnabledTooltip = 'Limita os quadros não gerados (base) com precisão para frame times estáveis. A geração de quadros multiplica os FPS exibidos acima disso.'
            FramePacerTargetFps = 'FPS base alvo'
            FramePacerTargetFpsTooltip = 'FPS não gerados (base) alvo antes da geração de quadros (ex.: 60 FPS base = 120 exibidos em 2×, 180 em 3×).'
        }
        pl = @{
            Heading = 'Generowanie klatek'
            Enabled = 'Włącz generowanie klatek'
            EnabledTooltip = 'Wstawia wygenerowane klatki pomiędzy klatki renderowane przez grę.'
            Multiplier = 'Mnożnik'
            MultiplierTooltip = '2× jest zalecane dla najlepszego balansu płynności i stabilności.'
            Recommended = '2× — Zalecane'
            FramePacerEnabled = 'Frame Pacer (limit bazowych FPS)'
            FramePacerEnabledTooltip = 'Precyzyjnie ogranicza niewygenerowane (bazowe) klatki gry dla równych czasów klatek. Generowanie klatek mnoży wyświetlane FPS ponad ten limit.'
            FramePacerTargetFps = 'Docelowe bazowe FPS'
            FramePacerTargetFpsTooltip = 'Docelowe niewygenerowane (bazowe) FPS przed generowaniem klatek (np. 60 bazowych = 120 wyświetlanych przy 2×, 180 przy 3×).'
        }
        ru = @{
            Heading = 'Генерация кадров'
            Enabled = 'Включить генерацию кадров'
            EnabledTooltip = 'Вставляет сгенерированные кадры между кадрами, отрисованными игрой.'
            Multiplier = 'Множитель'
            MultiplierTooltip = 'Для оптимального баланса плавности и стабильности рекомендуется 2×.'
            Recommended = '2× — Рекомендуется'
            FramePacerEnabled = 'Frame Pacer (лимит базовых FPS)'
            FramePacerEnabledTooltip = 'Точно ограничивает несгенерированные (базовые) кадры для ровного времени кадра. Генерация кадров умножает отображаемый FPS поверх лимита.'
            FramePacerTargetFps = 'Целевой базовый FPS'
            FramePacerTargetFpsTooltip = 'Целевой несгенерированный (базовый) FPS до генерации кадров (напр., 60 базовых = 120 при 2×, 180 при 3×).'
        }
        zh = @{
            Heading = '帧生成'
            Enabled = '启用帧生成'
            EnabledTooltip = '在游戏渲染的帧之间插入生成帧。'
            Multiplier = '倍数'
            MultiplierTooltip = '建议使用 2×，以获得流畅度和稳定性的最佳平衡。'
            Recommended = '2× — 推荐'
            FramePacerEnabled = '帧节奏限制 (基础 FPS 上限)'
            FramePacerEnabledTooltip = '使用高精度帧节奏器限制未生成的（基础）游戏帧以获得平稳帧时间，帧生成会在其基础上倍增显示帧率。'
            FramePacerTargetFps = '目标基础帧率'
            FramePacerTargetFpsTooltip = '帧生成前的目标未生成（基础）FPS（例如 60 基础 FPS = 2× 时显示 120，3× 时显示 180）。'
        }
        ja = @{
            Heading = 'フレーム生成'
            Enabled = 'フレーム生成を有効にする'
            EnabledTooltip = 'ゲームがレンダリングしたフレームの間に生成フレームを挿入します。'
            Multiplier = '倍率'
            MultiplierTooltip = '滑らかさと安定性のバランスには 2× を推奨します。'
            Recommended = '2× — 推奨'
            FramePacerEnabled = 'フレームペーサー (ベース FPS 上限)'
            FramePacerEnabledTooltip = '生成前のベースフレームを高精度に制限し、フレームタイムを安定させます。フレーム生成はその上から表示 FPS を倍増します。'
            FramePacerTargetFps = '目標ベース FPS'
            FramePacerTargetFpsTooltip = 'フレーム生成前の目標ベース FPS（例: ベース 60 FPS = 2× で 120 表示、3× で 180 表示）。'
        }
        ko = @{
            Heading = '프레임 생성'
            Enabled = '프레임 생성 활성화'
            EnabledTooltip = '게임에서 렌더링한 프레임 사이에 생성된 프레임을 삽입합니다.'
            Multiplier = '배율'
            MultiplierTooltip = '부드러움과 안정성의 균형을 위해 2×를 권장합니다.'
            Recommended = '2× — 권장'
            FramePacerEnabled = '프레임 페이서 (기본 FPS 제한)'
            FramePacerEnabledTooltip = '생성되지 않은 기본 게임 프레임을 고정밀로 제한해 프레임 타임을 일정하게 유지합니다. 프레임 생성이 그 위에 표시 FPS를 배수로 높입니다.'
            FramePacerTargetFps = '목표 기본 FPS'
            FramePacerTargetFpsTooltip = '프레임 생성 전 목표 기본 FPS입니다 (예: 기본 60 FPS = 2×에서 120 표시, 3×에서 180 표시).'
        }
    }
    return $strings[(Get-BeamFGGameLanguage -UserRoot $UserRoot)]
}

function Get-BeamFGDataRoot {
    param([Parameter(Mandatory)][string]$UserRoot)
    return Join-Path $UserRoot 'Beam-FG'
}

function Get-BeamFGStatePath {
    param([Parameter(Mandatory)][string]$UserRoot)
    return Join-Path (Get-BeamFGDataRoot -UserRoot $UserRoot) $script:StateFileName
}

. (Join-Path $PSScriptRoot 'Core\Beam-FG.Recovery.ps1')

function Get-BeamNGLauncherIniPath {
    param([string]$LauncherIni)
    if (-not [string]::IsNullOrWhiteSpace($LauncherIni)) {
        return [System.IO.Path]::GetFullPath($LauncherIni)
    }
    $localAppData = [Environment]::GetFolderPath([Environment+SpecialFolder]::LocalApplicationData)
    return Join-Path $localAppData 'BeamNG\BeamNG.drive.ini'
}

function Get-BeamNGIdentity {
    param(
        [Parameter(Mandatory)][string]$GameRoot,
        [string]$LauncherIni
    )
    $executable = Join-Path $GameRoot 'Bin64\BeamNG.drive.x64.exe'
    $version = $null
    $launcherPath = Get-BeamNGLauncherIniPath -LauncherIni $LauncherIni
    if (Test-Path -LiteralPath $launcherPath -PathType Leaf) {
        foreach ($line in Get-Content -LiteralPath $launcherPath) {
            if ($line -match '^\s*version\s*=\s*(.+?)\s*$') {
                $version = $Matches[1].Trim().Trim('"')
                break
            }
        }
    }
    if ([string]::IsNullOrWhiteSpace($version)) {
        $version = [string](Get-Item -LiteralPath $executable).VersionInfo.FileVersion
    }
    if ([string]::IsNullOrWhiteSpace($version)) { $version = 'unknown' }
    return [pscustomobject][ordered]@{
        version = $version
        executable = [System.IO.Path]::GetFullPath($executable)
        executableSha256 = Get-FileSha256 -Path $executable
    }
}

function Read-BeamFGState {
    param(
        [Parameter(Mandatory)][string]$UserRoot,
        [switch]$AllowBackup
    )
    $primary = Get-BeamFGStatePath -UserRoot $UserRoot
    $legacyRoot = [System.IO.Path]::GetFullPath((Join-Path $UserRoot $script:LegacyProductName)).TrimEnd('\')
    $legacyPrimary = Join-Path $legacyRoot $script:StateFileName
    $candidates = [System.Collections.Generic.List[string]]::new()
    if (Test-Path -LiteralPath $primary -PathType Leaf) { $candidates.Add($primary) }
    if ($AllowBackup) {
        $backupRoot = Join-Path (Get-BeamFGDataRoot -UserRoot $UserRoot) 'backups'
        if (Test-Path -LiteralPath $backupRoot -PathType Container) {
            foreach ($file in Get-ChildItem -LiteralPath $backupRoot -Filter 'installation-state.json' -Recurse -File -Force | Sort-Object LastWriteTime -Descending) {
                $candidates.Add($file.FullName)
            }
        }
    }
    if (Test-Path -LiteralPath $legacyPrimary -PathType Leaf) { $candidates.Add($legacyPrimary) }
    if ($AllowBackup) {
        $legacyBackupRoot = Join-Path $legacyRoot 'backups'
        if (Test-Path -LiteralPath $legacyBackupRoot -PathType Container) {
            foreach ($file in Get-ChildItem -LiteralPath $legacyBackupRoot -Filter 'installation-state.json' -Recurse -File -Force | Sort-Object LastWriteTime -Descending) {
                $candidates.Add($file.FullName)
            }
        }
    }
    foreach ($candidate in $candidates) {
        try {
            $state = Get-Content -LiteralPath $candidate -Raw | ConvertFrom-Json
            if ([string]$state.product -in @($script:ProductName, $script:LegacyProductName) -and $state.PSObject.Properties.Name -contains 'targets') {
                $isLegacy = ($candidate -ne $primary) -and $candidate.StartsWith($legacyRoot + '\', [System.StringComparison]::OrdinalIgnoreCase)
                return [pscustomobject]@{
                    state = $state
                    path = $candidate
                    primaryPath = $primary
                    recovered = ($candidate -ne $primary)
                    isLegacyState = $isLegacy
                }
            }
        } catch {
            # Continue to the redundant state copy when the primary file is damaged.
        }
    }
    return $null
}

function Assert-BeamFGPayloadIntegrity {
    param([Parameter(Mandatory)][string]$PackageRoot)
    $manifestPath = Join-Path $PackageRoot 'payload\manifest.json'
    if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) { throw "Payload manifest not found: $manifestPath" }
    $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
    $packageVersion = (Get-Content -LiteralPath (Join-Path $PackageRoot 'VERSION') -Raw).Trim()
    if ([string]$manifest.packageVersion -ne $packageVersion) {
        throw "Payload manifest version $($manifest.packageVersion) does not match package version $packageVersion."
    }
    foreach ($entry in @($manifest.files)) {
        $relative = ([string]$entry.path).Replace('/', '\')
        $path = [System.IO.Path]::GetFullPath((Join-Path (Join-Path $PackageRoot 'payload') $relative))
        if (-not (Test-PathUnderRoot -Path $path -Roots @((Join-Path $PackageRoot 'payload')))) { throw "Unsafe payload path: $relative" }
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Payload file is missing: $relative" }
        if ((Get-Item -LiteralPath $path).Length -ne [long]$entry.size) { throw "Payload size mismatch: $relative" }
        if ((Get-FileSha256 -Path $path) -ne ([string]$entry.sha256).ToLowerInvariant()) { throw "Payload checksum mismatch: $relative" }
    }
    return $manifest
}

function Get-NvidiaSmiPath {
    $candidates = @(
        (Join-Path $env:SystemRoot 'System32\nvidia-smi.exe'),
        (Join-Path $env:ProgramFiles 'NVIDIA Corporation\NVSMI\nvidia-smi.exe')
    )
    foreach ($candidate in $candidates) {
        if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
    }

    $command = Get-Command nvidia-smi.exe -ErrorAction SilentlyContinue
    if ($null -ne $command) { return $command.Source }
    return $null
}

function Get-NvidiaRtxAdaptersFromDriver {
    $nvidiaSmi = Get-NvidiaSmiPath
    if ([string]::IsNullOrWhiteSpace([string]$nvidiaSmi)) { return @() }

    try {
        $output = @(& $nvidiaSmi '--query-gpu=name,compute_cap' '--format=csv,noheader' 2>$null)
        if ($LASTEXITCODE -ne 0) { return @() }
    } catch {
        return @()
    }

    $adapters = foreach ($line in $output) {
        $match = [regex]::Match([string]$line, '^(?<name>.+),\s*(?<capability>\d+\.\d+)\s*$')
        if ($match.Success -and $match.Groups['name'].Value -match '(?i)\bRTX\b') {
            [pscustomobject]@{
                Name = $match.Groups['name'].Value.Trim()
                ComputeCapability = $match.Groups['capability'].Value
            }
        }
    }
    return @($adapters)
}

function Resolve-NvidiaRtxAdapterProfile {
    param(
        [Parameter(Mandatory)][string]$Name,
        [string]$ComputeCapability
    )

    if ($Name -notmatch '(?i)\bRTX\b') { return $null }

    if (-not [string]::IsNullOrWhiteSpace($ComputeCapability)) {
        switch ($ComputeCapability.Trim()) {
            '7.5' { return [pscustomobject]@{ Profile = 'LegacyRTX'; Gpu = $Name } }
            '8.6' { return [pscustomobject]@{ Profile = 'LegacyRTX'; Gpu = $Name } }
            '8.9' { return [pscustomobject]@{ Profile = 'NativeRTX'; Gpu = $Name } }
            '12.0' { return [pscustomobject]@{ Profile = 'NativeRTX'; Gpu = $Name } }
            default { return $null }
        }
    }

    if ($Name -match '(?i)\b(Ada(?:\s+Lovelace)?|Blackwell)\b') {
        return [pscustomobject]@{ Profile = 'NativeRTX'; Gpu = $Name }
    }
    if ($Name -match '(?i)\b(Turing|Ampere)\b') {
        return [pscustomobject]@{ Profile = 'LegacyRTX'; Gpu = $Name }
    }
    if ($Name -match '(?i)\bGeForce\s+RTX\s+(20|30)\d{2}\b' -or
        $Name -match '(?i)\bRTX\s+A\d{3,4}\b' -or
        $Name -match '(?i)\bQuadro\s+RTX\b' -or
        $Name -match '(?i)\bTITAN\s+RTX\b') {
        return [pscustomobject]@{ Profile = 'LegacyRTX'; Gpu = $Name }
    }
    if ($Name -match '(?i)\bGeForce\s+RTX\s+(40|50)\d{2}\b') {
        return [pscustomobject]@{ Profile = 'NativeRTX'; Gpu = $Name }
    }
    return $null
}

function Select-NvidiaRtxProfile {
    param([Parameter(Mandatory)][object[]]$Adapters)

    $resolved = @($Adapters | ForEach-Object {
        Resolve-NvidiaRtxAdapterProfile -Name ([string]$_.Name) -ComputeCapability ([string]$_.ComputeCapability)
    } | Where-Object { $null -ne $_ })
    if ($resolved.Count -ne $Adapters.Count) {
        $descriptions = @($Adapters | ForEach-Object {
            $capability = if ([string]::IsNullOrWhiteSpace([string]$_.ComputeCapability)) { 'unknown architecture' } else { "SM $($_.ComputeCapability)" }
            "$($_.Name) ($capability)"
        })
        throw "Unsupported or unvalidated NVIDIA RTX architecture: $($descriptions -join ', '). Supported compute capabilities are 7.5, 8.6, 8.9, and 12.0."
    }

    $profiles = @($resolved | Select-Object -ExpandProperty Profile -Unique)
    if ($profiles.Count -ne 1) {
        throw "Multiple NVIDIA RTX architecture generations were detected. Use -Profile LegacyRTX or -Profile NativeRTX to select the GPU used by BeamNG."
    }
    return $resolved[0]
}

function Get-WindowsGraphicsAdapterNames {
    try {
        $names = @(Get-CimInstance Win32_VideoController -ErrorAction Stop | ForEach-Object {
            ([string]$_.Name).Trim()
        } | Where-Object {
            -not [string]::IsNullOrWhiteSpace($_) -and
            $_ -notmatch '(?i)Microsoft Basic (Display|Render)' -and
            $_ -notmatch '(?i)Remote Display'
        } | Select-Object -Unique)
    } catch {
        throw "Unable to detect the GPU. Details: $($_.Exception.Message)"
    }

    if ($names.Count -eq 0) {
        throw 'Unable to detect a hardware graphics adapter.'
    }
    return $names
}

function Get-BeamFGProfile {
    param([ValidateSet('Auto', 'LegacyRTX', 'NativeRTX', 'Universal')][string]$Profile = 'Auto')

    if ($Profile -ne 'Auto') {
        return [pscustomobject]@{ Profile = $Profile; Gpu = 'Profile forced from the command line' }
    }

    $driverAdapters = @(Get-NvidiaRtxAdaptersFromDriver)
    if ($driverAdapters.Count -gt 0) {
        $resolvedAdapters = @($driverAdapters | ForEach-Object {
            Resolve-NvidiaRtxAdapterProfile -Name ([string]$_.Name) -ComputeCapability ([string]$_.ComputeCapability)
        } | Where-Object { $null -ne $_ })
        if ($resolvedAdapters.Count -eq $driverAdapters.Count) {
            return Select-NvidiaRtxProfile -Adapters $driverAdapters
        }
        return [pscustomobject]@{
            Profile = 'Universal'
            Gpu = (@($driverAdapters | ForEach-Object { [string]$_.Name }) -join ', ')
        }
    }

    $gpuNames = @(Get-WindowsGraphicsAdapterNames)
    $rtxAdapters = @($gpuNames | Where-Object { $_ -match '(?i)NVIDIA.*\bRTX\b' } | ForEach-Object {
        [pscustomobject]@{ Name = $_; ComputeCapability = $null }
    })
    $resolvedRtxAdapters = @($rtxAdapters | ForEach-Object {
        Resolve-NvidiaRtxAdapterProfile -Name ([string]$_.Name) -ComputeCapability $null
    } | Where-Object { $null -ne $_ })
    if ($rtxAdapters.Count -gt 0 -and $resolvedRtxAdapters.Count -eq $rtxAdapters.Count) {
        return Select-NvidiaRtxProfile -Adapters $rtxAdapters
    }

    return [pscustomobject]@{ Profile = 'Universal'; Gpu = ($gpuNames -join ', ') }
}

function Get-FileSha256 {
    param([Parameter(Mandatory)][string]$Path)
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Test-MutableRuntimeFile {
    param([Parameter(Mandatory)][string]$RelativePath)

    return $RelativePath.Replace('\', '/').StartsWith('logs/', [System.StringComparison]::OrdinalIgnoreCase)
}

function Get-DirectorySha256 {
    param([Parameter(Mandatory)][string]$Path)

    $root = [System.IO.Path]::GetFullPath($Path).TrimEnd('\')
    $lines = foreach ($file in Get-ChildItem -LiteralPath $root -Recurse -File -Force | Sort-Object FullName) {
        $relativePath = $file.FullName.Substring($root.Length).TrimStart('\').Replace('\', '/')
        if (-not (Test-MutableRuntimeFile -RelativePath $relativePath)) {
            "$($relativePath.ToLowerInvariant())|$(Get-FileSha256 -Path $file.FullName)"
        }
    }
    $bytes = [System.Text.Encoding]::UTF8.GetBytes(($lines -join "`n"))
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        return ([BitConverter]::ToString($sha.ComputeHash($bytes))).Replace('-', '').ToLowerInvariant()
    } finally {
        $sha.Dispose()
    }
}

function Get-DirectoryFileRecords {
    param([Parameter(Mandatory)][string]$Path)

    $root = [System.IO.Path]::GetFullPath($Path).TrimEnd('\')
    return @(Get-ChildItem -LiteralPath $root -Recurse -File -Force | Sort-Object FullName | ForEach-Object {
        $relativePath = $_.FullName.Substring($root.Length).TrimStart('\').Replace('\', '/')
        if (-not (Test-MutableRuntimeFile -RelativePath $relativePath)) {
            [pscustomobject][ordered]@{
                relativePath = $relativePath
                sha256 = Get-FileSha256 -Path $_.FullName
            }
        }
    })
}

function Test-InstalledDirectoryFiles {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)]$InstalledFiles,
        [string[]]$ExcludedRelativePaths = @()
    )

    $excludedSet = [System.Collections.Generic.HashSet[string]]::new(
        [System.StringComparer]::OrdinalIgnoreCase
    )
    foreach ($excludedPath in @($ExcludedRelativePaths)) {
        if (-not [string]::IsNullOrWhiteSpace($excludedPath)) {
            [void]$excludedSet.Add($excludedPath.Replace('\', '/').TrimStart('/'))
        }
    }

    $expectedFiles = @($InstalledFiles | Where-Object {
        $rel = ([string]$_.relativePath).Replace('\', '/')
        -not (Test-MutableRuntimeFile -RelativePath $rel) -and -not $excludedSet.Contains($rel)
    })
    $currentFiles = @(Get-DirectoryFileRecords -Path $Path | Where-Object {
        $rel = ([string]$_.relativePath).Replace('\', '/')
        -not (Test-MutableRuntimeFile -RelativePath $rel) -and -not $excludedSet.Contains($rel)
    })
    if ($currentFiles.Count -ne $expectedFiles.Count) {
        return $false
    }

    $currentHashes = [System.Collections.Generic.Dictionary[string, string]]::new(
        [System.StringComparer]::OrdinalIgnoreCase
    )
    foreach ($file in $currentFiles) {
        $currentHashes[[string]$file.relativePath] = [string]$file.sha256
    }
    foreach ($file in $expectedFiles) {
        $relativePath = [string]$file.relativePath
        if (-not $currentHashes.ContainsKey($relativePath) -or
            $currentHashes[$relativePath] -ne [string]$file.sha256) {
            return $false
        }
    }
    return $true
}

function Test-InstalledDirectoryContainsExpectedFiles {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)]$InstalledFiles
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Container)) { return $false }
    $currentHashes = [System.Collections.Generic.Dictionary[string, string]]::new(
        [System.StringComparer]::OrdinalIgnoreCase
    )
    foreach ($file in @(Get-DirectoryFileRecords -Path $Path)) {
        $currentHashes[[string]$file.relativePath] = [string]$file.sha256
    }
    foreach ($file in @($InstalledFiles | Where-Object {
        -not (Test-MutableRuntimeFile -RelativePath ([string]$_.relativePath))
    })) {
        $relativePath = [string]$file.relativePath
        if (-not $currentHashes.ContainsKey($relativePath) -or
            $currentHashes[$relativePath] -ne [string]$file.sha256) {
            return $false
        }
    }
    return $true
}

function Get-IniSettings {
    param([Parameter(Mandatory)][string]$Path)

    $settings = [System.Collections.Generic.Dictionary[string, string]]::new(
        [System.StringComparer]::OrdinalIgnoreCase
    )
    $section = ''
    foreach ($line in Get-Content -LiteralPath $Path) {
        $trimmedLine = $line.Trim()
        if ([string]::IsNullOrWhiteSpace($trimmedLine) -or
            $trimmedLine.StartsWith(';') -or
            $trimmedLine.StartsWith('#')) {
            continue
        }
        if ($trimmedLine -match '^\[(.+)\]$') {
            $section = $Matches[1].Trim()
        } elseif ($trimmedLine -match '^([^=]+)=(.*)$') {
            $qualifiedKey = "$section`n$($Matches[1].Trim())"
            $settings[$qualifiedKey] = $Matches[2].Trim()
        }
    }
    return $settings
}

function Test-IniSemanticMatch {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string]$ReferencePath
    )

    $currentSettings = Get-IniSettings -Path $Path
    $requiredSettings = Get-IniSettings -Path $ReferencePath
    $mutableSettings = @(
        "Log`nLogToFile",
        "Log`nLogLevel"
    )
    foreach ($requiredSetting in $requiredSettings.GetEnumerator()) {
        if ($mutableSettings -contains $requiredSetting.Key) { continue }
        if (-not $currentSettings.ContainsKey($requiredSetting.Key) -or
            $currentSettings[$requiredSetting.Key] -cne $requiredSetting.Value) {
            return $false
        }
    }
    return $true
}

function Get-PathSha256 {
    param([Parameter(Mandatory)][string]$Path)
    if (Test-Path -LiteralPath $Path -PathType Leaf) { return Get-FileSha256 -Path $Path }
    if (Test-Path -LiteralPath $Path -PathType Container) { return Get-DirectorySha256 -Path $Path }
    return $null
}

function Test-PathUnderRoot {
    param(
        [Parameter(Mandatory)][string]$Path,
        [Parameter(Mandatory)][string[]]$Roots
    )
    $full = [System.IO.Path]::GetFullPath($Path).TrimEnd('\')
    foreach ($root in $Roots) {
        $allowed = [System.IO.Path]::GetFullPath($root).TrimEnd('\')
        if ($full.Equals($allowed, [System.StringComparison]::OrdinalIgnoreCase) -or
            $full.StartsWith($allowed + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
            return $true
        }
    }
    return $false
}

function Clear-BeamNGShaderCache {
    param([Parameter(Mandatory)][string]$UserRoot)

    $tempRoot = [System.IO.Path]::GetFullPath((Join-Path $UserRoot 'temp')).TrimEnd('\')
    $shaderCachePath = [System.IO.Path]::GetFullPath((Join-Path $tempRoot 'shaders')).TrimEnd('\')
    if (-not (Test-PathUnderRoot -Path $shaderCachePath -Roots @($tempRoot))) {
        throw "Shader cache is outside the BeamNG temporary folder: $shaderCachePath"
    }
    if (Test-Path -LiteralPath $shaderCachePath -PathType Container) {
        Remove-Item -LiteralPath $shaderCachePath -Recurse -Force
    }
}

function Write-JsonFile {
    param(
        [Parameter(Mandatory)]$Value,
        [Parameter(Mandatory)][string]$Path,
        [int]$Depth = 20
    )
    $parent = Split-Path -Parent $Path
    New-Item -ItemType Directory -Path $parent -Force | Out-Null
    $json = $Value | ConvertTo-Json -Depth $Depth
    [System.IO.File]::WriteAllText($Path, $json, [System.Text.UTF8Encoding]::new($false))
}

function Copy-TargetWithBackup {
    param(
        [Parameter(Mandatory)][string]$Source,
        [Parameter(Mandatory)][string]$Destination,
        [Parameter(Mandatory)][string]$BackupRoot,
        [Parameter(Mandatory)][int]$Index
    )
    if (-not (Test-Path -LiteralPath $Source)) {
        throw "Package file is missing: $Source"
    }

    $isDirectory = Test-Path -LiteralPath $Source -PathType Container
    $existed = Test-Path -LiteralPath $Destination
    $backupName = ('target-{0:d3}' -f $Index)
    $backupPath = Join-Path $BackupRoot $backupName
    $originalHash = $null
    if ($existed) {
        $originalHash = Get-PathSha256 -Path $Destination
        Copy-Item -LiteralPath $Destination -Destination $backupPath -Recurse -Force
    }

    if (Test-Path -LiteralPath $Destination) {
        Remove-Item -LiteralPath $Destination -Recurse -Force
    }
    New-Item -ItemType Directory -Path (Split-Path -Parent $Destination) -Force | Out-Null
    Copy-Item -LiteralPath $Source -Destination $Destination -Recurse -Force

    return [pscustomobject][ordered]@{
        destination = [System.IO.Path]::GetFullPath($Destination)
        existed = $existed
        backupName = $backupName
        isDirectory = $isDirectory
        originalSha256 = $originalHash
        installedSha256 = Get-PathSha256 -Path $Destination
        installedFiles = if ($isDirectory) { Get-DirectoryFileRecords -Path $Destination } else { $null }
    }
}

function Backup-WritableTarget {
    param(
        [Parameter(Mandatory)][string]$Destination,
        [Parameter(Mandatory)][string]$BackupRoot,
        [Parameter(Mandatory)][int]$Index
    )
    $existed = Test-Path -LiteralPath $Destination
    $backupName = ('target-{0:d3}' -f $Index)
    $originalHash = $null
    if ($existed) {
        $originalHash = Get-PathSha256 -Path $Destination
        Copy-Item -LiteralPath $Destination -Destination (Join-Path $BackupRoot $backupName) -Recurse -Force
    }
    return [pscustomobject][ordered]@{
        destination = [System.IO.Path]::GetFullPath($Destination)
        existed = $existed
        backupName = $backupName
        isDirectory = $false
        originalSha256 = $originalHash
        installedSha256 = $null
    }
}

function Resolve-TrackedBackupPath {
    param(
        [Parameter(Mandatory)][string]$Root,
        [Parameter(Mandatory)][string]$BackupName
    )

    $resolvedRoot = [System.IO.Path]::GetFullPath($Root).TrimEnd('\')
    $resolvedPath = [System.IO.Path]::GetFullPath((Join-Path $resolvedRoot $BackupName))
    if (-not (Test-PathUnderRoot -Path $resolvedPath -Roots @($resolvedRoot))) {
        throw "Unsafe tracked backup path: $resolvedPath"
    }
    return $resolvedPath
}

function Restore-TrackedTarget {
    param(
        [Parameter(Mandatory)]$Target,
        [Parameter(Mandatory)][string]$BackupRoot,
        [Parameter(Mandatory)][string[]]$AllowedRoots,
        [string]$RecoveryRoot,
        [string]$GameRoot
    )
    $destination = [System.IO.Path]::GetFullPath([string]$Target.destination)
    if (-not (Test-PathUnderRoot -Path $destination -Roots $AllowedRoots)) {
        throw "Restore target is outside the allowed folders: $destination"
    }

    $isGameTarget = -not [string]::IsNullOrWhiteSpace($GameRoot) -and
        (Test-PathUnderRoot -Path $destination -Roots @($GameRoot))
    if (Test-Path -LiteralPath $destination) {
        $currentHash = Get-PathSha256 -Path $destination
        $installedHash = [string]$Target.installedSha256
        $changedOutsideBeamFG = -not [string]::IsNullOrWhiteSpace($installedHash) -and
            $currentHash -ne $installedHash
        if ($changedOutsideBeamFG -and -not [string]::IsNullOrWhiteSpace($RecoveryRoot)) {
            New-Item -ItemType Directory -Path $RecoveryRoot -Force | Out-Null
            $recoveryPath = Resolve-TrackedBackupPath -Root $RecoveryRoot -BackupName ([string]$Target.backupName)
            Copy-Item -LiteralPath $destination -Destination $recoveryPath -Recurse -Force
        }
        $isRecognizedBeamFGTarget = Test-TrackedTargetOwnedByBeamFG -Target $Target -Destination $destination
        if ($isGameTarget -and $changedOutsideBeamFG -and -not $isRecognizedBeamFGTarget) {
            # A game update or another tool may have replaced this path. Keep the unknown file instead of
            # restoring an older backup or deleting a file that no longer belongs to Beam-FG.
            return
        }
        Remove-Item -LiteralPath $destination -Recurse -Force
    } elseif ($isGameTarget -and [bool]$Target.existed) {
        # Absence can be the current vanilla state after a game update. Never restore an old game file blindly.
        return
    }

    if ([bool]$Target.existed) {
        $source = Resolve-TrackedBackupPath -Root $BackupRoot -BackupName ([string]$Target.backupName)
        if (-not (Test-Path -LiteralPath $source)) {
            throw "Original backup is missing: $source"
        }
        New-Item -ItemType Directory -Path (Split-Path -Parent $destination) -Force | Out-Null
        Copy-Item -LiteralPath $source -Destination $destination -Recurse -Force
    }
}

function Test-TrackedTargetOwnedByBeamFG {
    param(
        [Parameter(Mandatory)]$Target,
        [Parameter(Mandatory)][string]$Destination
    )

    $currentHash = Get-PathSha256 -Path $Destination
    if (-not [string]::IsNullOrWhiteSpace([string]$Target.installedSha256) -and
        $currentHash -eq [string]$Target.installedSha256) {
        return $true
    }

    $name = [System.IO.Path]::GetFileName($Destination)
    if ($name.Equals('Beam-FG.ini', [System.StringComparison]::OrdinalIgnoreCase) -or
        $name.Equals('FrameGenNG.ini', [System.StringComparison]::OrdinalIgnoreCase)) {
        return Test-BeamFGRuntimeConfigFile -Path $Destination
    }
    if ($name.Equals('FGNGEngine.ini', [System.StringComparison]::OrdinalIgnoreCase)) {
        if (-not (Test-Path -LiteralPath $Destination -PathType Leaf)) { return $false }
        $firstLine = Get-Content -LiteralPath $Destination -TotalCount 1
        return ($firstLine -ceq '; Beam-FG RTX 20/30 compatibility engine configuration.') -or
            ($firstLine -ceq '; FrameGenNG compatibility engine configuration.')
    }
    if ([bool]$Target.isDirectory -and
        $Target.PSObject.Properties.Name -contains 'installedFiles' -and
        $null -ne $Target.installedFiles) {
        return Test-InstalledDirectoryContainsExpectedFiles -Path $Destination -InstalledFiles $Target.installedFiles
    }
    return $false
}

function Assert-TrackedTargetBackupsAvailable {
    param(
        [Parameter(Mandatory)]$Targets,
        [Parameter(Mandatory)][string]$BackupRoot
    )

    foreach ($target in @($Targets | Where-Object { [bool]$_.existed })) {
        $backupPath = Resolve-TrackedBackupPath -Root $BackupRoot -BackupName ([string]$target.backupName)
        if (-not (Test-Path -LiteralPath $backupPath)) {
            throw "Original backup is missing: $backupPath"
        }
    }
}

function New-BeamFGToggleItem {
    param(
        [Parameter(Mandatory)][string]$Label,
        [Parameter(Mandatory)][string]$Tooltip,
        [Parameter(Mandatory)][string]$VisibleCondition
    )

    return [pscustomobject][ordered]@{
        version = '0.40'; label = $Label; tooltip = $Tooltip
        setting = $script:SettingsEnabledKey; interactive = $true; condition_always_off = $false
        condition_not_shipping = $false; condition_simplemenu = ''; condition_visible = $VisibleCondition
        condition_enabled = ''; itemType = 'checkbox'; component = 'OptionsCheckbox'; separateLabel = $true
        manualApply = $false; manualLua = ''; lua = ''; luaOff = ''; valueOn = $true; valueOff = $false
        search = @('label', 'caption', 'tooltip', 'setting')
    }
}

function Get-GraphicsLayoutPatch {
    param(
        [Parameter(Mandatory)][string]$SourcePath,
        [Parameter(Mandatory)][string]$UserRoot
    )
    $layout = ConvertFrom-BeamFGJsonFile -Path $SourcePath
    $text = Get-BeamFGGameStrings -UserRoot $UserRoot
    $graphics = @(Get-BeamFGJsonProperty -Object $layout -Name 'items' | Where-Object {
        (Test-BeamFGJsonProperty -Object $_ -Name 'categoryId') -and
        (Get-BeamFGJsonProperty -Object $_ -Name 'categoryId') -eq 'graphics'
    })
    if ($graphics.Count -ne 1) { throw "BeamNG graphics category is missing or ambiguous: $($graphics.Count)" }

    $groups = @(Get-BeamFGJsonProperty -Object $graphics[0] -Name 'items' | Where-Object {
        (Test-BeamFGJsonProperty -Object $_ -Name 'items') -and
        @((Get-BeamFGJsonProperty -Object $_ -Name 'items') | Where-Object {
            (Test-BeamFGJsonProperty -Object $_ -Name 'setting') -and
            (Get-BeamFGJsonProperty -Object $_ -Name 'setting') -eq 'GraphicAntialiasType'
        }).Count -eq 1
    })
    if ($groups.Count -ne 1) { throw "BeamNG upscaling group is missing or ambiguous: $($groups.Count)" }

    $groupItems = @(Get-BeamFGJsonProperty -Object $groups[0] -Name 'items')
    $alreadyPatched = @($groupItems | Where-Object {
        (Test-BeamFGJsonProperty -Object $_ -Name 'setting') -and
        (Get-BeamFGJsonProperty -Object $_ -Name 'setting') -eq $script:SettingsEnabledKey
    }).Count -gt 0
    if ($alreadyPatched) { return $layout }

    $fgItems = @(
        [pscustomobject][ordered]@{
            version = '0.40'; label = $text.Heading; interactive = $false
            condition_always_off = $false; condition_not_shipping = $false; condition_simplemenu = ''
            condition_visible = 'BeamFGSupportedUpscalerSelected'; condition_enabled = ''; itemType = 'heading'
            component = 'OptionsHeading'; icon = '_empty'; variant = 'h4'; search = @('label')
        },
        (New-BeamFGToggleItem -Label $text.Enabled -Tooltip $text.EnabledTooltip `
            -VisibleCondition 'BeamFGMultiFrameUpscalerSelected'),
        (New-BeamFGToggleItem -Label "$($text.Enabled) (2×)" -Tooltip $text.EnabledTooltip `
            -VisibleCondition 'BeamFGFixedMultiplierUpscalerSelected'),
        [pscustomobject][ordered]@{
            version = '0.40'; label = $text.Multiplier
            tooltip = $text.MultiplierTooltip
            setting = $script:SettingsMultiplierKey; interactive = $true; condition_always_off = $false
            condition_not_shipping = $false; condition_simplemenu = ''; condition_visible = 'BeamFGMultiFrameUpscalerSelected'
            condition_enabled = $script:SettingsEnabledKey; itemType = 'options'; component = 'BngSmartSelect'
            separateLabel = $true; manualApply = $false; manualLua = ''; optionsSource = ''
            options = @(
                [pscustomobject][ordered]@{ value = 2; label = $text.Recommended },
                [pscustomobject][ordered]@{ value = 3; label = '3×' },
                [pscustomobject][ordered]@{ value = 4; label = '4×' }
            )
            lua = ''; basic_interaction = $false
            search = @('label', 'caption', 'tooltip', 'setting', 'optionsSource', 'options')
        },
        [pscustomobject][ordered]@{
            version = '0.40'; label = $text.FramePacerEnabled; tooltip = $text.FramePacerEnabledTooltip
            setting = $script:SettingsFramePacerEnabledKey; interactive = $true; condition_always_off = $false
            condition_not_shipping = $false; condition_simplemenu = ''; condition_visible = 'BeamFGSupportedUpscalerSelected'
            condition_enabled = ''; itemType = 'checkbox'; component = 'OptionsCheckbox'; separateLabel = $true
            manualApply = $false; manualLua = ''; lua = ''; luaOff = ''; valueOn = $true; valueOff = $false
            search = @('label', 'caption', 'tooltip', 'setting')
        },
        [pscustomobject][ordered]@{
            version = '0.40'; label = $text.FramePacerTargetFps; tooltip = $text.FramePacerTargetFpsTooltip
            setting = $script:SettingsFramePacerTargetFpsKey; interactive = $true; condition_always_off = $false
            condition_not_shipping = $false; condition_simplemenu = ''; condition_visible = 'BeamFGSupportedUpscalerSelected'
            condition_enabled = $script:SettingsFramePacerEnabledKey; itemType = 'slider'; component = 'BngSlider'
            separateLabel = $true; manualApply = $false; manualLua = ''; min = 20; max = 240; step = 1
            compact = $false; valueMultiplier = 1; unit = 'FPS'; lua = ''; basic_interaction = $false
            inputMin = $null; inputMax = $null; inputStep = $null
            search = @('label', 'caption', 'tooltip', 'setting')
        }
    )

    $newItems = [System.Collections.Generic.List[object]]::new()
    $inserted = $false
    foreach ($item in $groupItems) {
        $newItems.Add($item)
        if (-not $inserted -and (Test-BeamFGJsonProperty -Object $item -Name 'setting') -and
            (Get-BeamFGJsonProperty -Object $item -Name 'setting') -eq 'GraphicUpscalingSharpness') {
            foreach ($fgItem in $fgItems) { $newItems.Add($fgItem) }
            $inserted = $true
        }
    }
    if (-not $inserted) { throw 'Unable to find the Beam-FG control insertion point after the upscaling settings.' }
    Set-BeamFGJsonProperty -Object $groups[0] -Name 'items' -Value $newItems.ToArray()
    return $layout
}

function Get-ConditionsPatch {
    param(
        [Parameter(Mandatory)][string]$SourcePath,
        [Parameter(Mandatory)][ValidateSet('LegacyRTX', 'NativeRTX', 'Universal')][string]$Profile
    )
    $conditions = Get-Content -LiteralPath $SourcePath -Raw
    $requiredConditions = @(
        'BeamFGSupportedUpscalerSelected',
        'BeamFGMultiFrameUpscalerSelected',
        'BeamFGFixedMultiplierUpscalerSelected'
    )
    $missingConditions = @($requiredConditions | Where-Object { $conditions -notmatch "\b$($_)\s*\(" })
    if ($missingConditions.Count -eq 0) {
        return $conditions.Replace(
            'values.vulkanEnabled',
            '(String(SysInfo.videoAdapter.value || "").toLowerCase() === "vulkan")'
        )
    }

    $anchor = '(?ms)(    GraphicAntialiasEnabled\(values\) \{\r?\n      return values\.GraphicAntialiasType !== "off"\r?\n    \},)'
    if ($conditions -notmatch $anchor) { throw 'Unable to find the upscaling condition insertion point.' }
    $supportsDlssFrameGeneration = if ($Profile -eq 'Universal') { 'false' } else { 'true' }
    $addition = @"
`$1
    BeamFGSupportedUpscalerSelected(values) {
      const isVulkan = String(SysInfo.videoAdapter.value || "").toLowerCase() === "vulkan"
      const supportsDlssFrameGeneration = $supportsDlssFrameGeneration
      const supportedUpscalers = isVulkan
        ? []
        : ["xess", ...(supportsDlssFrameGeneration ? ["dlss"] : [])]
      return supportedUpscalers.includes(values.GraphicAntialiasType)
    },
    BeamFGMultiFrameUpscalerSelected(values) {
      const isVulkan = String(SysInfo.videoAdapter.value || "").toLowerCase() === "vulkan"
      return $supportsDlssFrameGeneration && !isVulkan && values.GraphicAntialiasType === "dlss"
    },
    BeamFGFixedMultiplierUpscalerSelected(values) {
      const isVulkan = String(SysInfo.videoAdapter.value || "").toLowerCase() === "vulkan"
      const supportedUpscalers = isVulkan
        ? []
        : ["xess"]
      return supportedUpscalers.includes(values.GraphicAntialiasType)
    },
"@
    return [regex]::Replace($conditions, $anchor, $addition, 1)
}

function Get-HdrEncoderPatch {
    param([Parameter(Mandatory)][string]$SourcePath)

    $source = [System.IO.File]::ReadAllText($SourcePath)

    $originalScRgbConstant = 'static const uint OutputMode_scRGB = 1;'
    $originalHdr10Constant = 'static const uint OutputMode_HDR10 = 2;'
    $hdr10Comparison = 'outputMode == OutputMode_HDR10'

    if ($source.Contains('BeamFGIsHdr10Output') -or $source.Contains('FrameGenNGIsHdr10Output')) {
        throw "The BeamNG HDR encoder already contains a Beam-FG bridge: $SourcePath"
    }
    if (-not $source.Contains($originalScRgbConstant) -or
        -not $source.Contains($originalHdr10Constant) -or
        -not $source.Contains($hdr10Comparison)) {
        throw "Unsupported BeamNG HDR encoder version: $SourcePath"
    }

    $bridge = @'
#if defined(BNG_VULKAN) || defined(__spirv__)
static const uint OutputMode_scRGB = 1;
static const uint OutputMode_HDR10 = 2;
static const uint OutputMode_HDR10Native = 2;
#else
static const uint OutputMode_scRGB = 0xFFFFFFFEu;
static const uint OutputMode_HDR10 = 1;
static const uint OutputMode_HDR10Native = 2;
#endif

// Vulkan keeps BeamNG's native scRGB modes; DX12 uses the HDR10 swapchain bridge.
bool BeamFGIsHdr10Output(uint outputMode)
{
   return outputMode == OutputMode_HDR10 || outputMode == OutputMode_HDR10Native;
}
'@

    $patched = $source.Replace($hdr10Comparison, 'BeamFGIsHdr10Output(outputMode)')
    $patched = $patched.Replace($originalHdr10Constant, '')
    $patched = $patched.Replace($originalScRgbConstant, $bridge)
    return $patched
}

function Get-OriginalSettingState {
    param([Parameter(Mandatory)]$Settings, [Parameter(Mandatory)][string]$Name)
    $exists = Test-BeamFGJsonProperty -Object $Settings -Name $Name
    return [pscustomobject][ordered]@{
        name = $Name
        existed = $exists
        value = if ($exists) { Get-BeamFGJsonProperty -Object $Settings -Name $Name } else { $null }
    }
}

function Restore-SettingState {
    param([Parameter(Mandatory)]$Settings, [Parameter(Mandatory)]$State)
    $name = [string]$State.name
    if ([bool]$State.existed) {
        Set-BeamFGJsonProperty -Object $Settings -Name $name -Value $State.value
    } else {
        Remove-BeamFGJsonProperty -Object $Settings -Name $name
    }
}

function Test-BeamFGLayoutItem {
    param([AllowNull()]$Item)

    if ($null -eq $Item) { return $false }
    if (Test-BeamFGJsonProperty -Object $Item -Name 'setting') {
        $settingName = [string](Get-BeamFGJsonProperty -Object $Item -Name 'setting')
        if ($settingName -in @($script:SettingsEnabledKey, $script:SettingsMultiplierKey, $script:SettingsFramePacerEnabledKey, $script:SettingsFramePacerTargetFpsKey)) {
            return $true
        }
    }
    if (Test-BeamFGJsonProperty -Object $Item -Name 'condition_visible') {
        $visibleCondition = [string](Get-BeamFGJsonProperty -Object $Item -Name 'condition_visible')
        if ($visibleCondition -in @(
            'BeamFGSupportedUpscalerSelected',
            'BeamFGMultiFrameUpscalerSelected',
            'BeamFGFixedMultiplierUpscalerSelected',
            'FrameGenNGSupportedUpscalerSelected',
            'FrameGenNGMultiFrameUpscalerSelected',
            'FrameGenNGFixedMultiplierUpscalerSelected'
        )) {
            return $true
        }
    }
    return $false
}

function Test-BeamFGJsonValueEqual {
    param(
        [AllowNull()]$Left,
        [AllowNull()]$Right
    )

    if ($null -eq $Left -and $null -eq $Right) { return $true }
    if ($null -eq $Left -or $null -eq $Right) { return $false }

    if ($Left -is [System.Collections.IDictionary] -and $Right -is [System.Collections.IDictionary]) {
        if ($Left.Count -ne $Right.Count) { return $false }
        foreach ($key in $Left.Keys) {
            if (-not ([System.Collections.IDictionary]$Right).Contains($key)) { return $false }
            if (-not (Test-BeamFGJsonValueEqual -Left $Left[$key] -Right $Right[$key])) { return $false }
        }
        return $true
    }

    if (($Left -is [System.Collections.IEnumerable]) -and -not ($Left -is [string]) -and
        ($Right -is [System.Collections.IEnumerable]) -and -not ($Right -is [string])) {
        $leftItems = @($Left)
        $rightItems = @($Right)
        if ($leftItems.Count -ne $rightItems.Count) { return $false }
        for ($i = 0; $i -lt $leftItems.Count; $i++) {
            if (-not (Test-BeamFGJsonValueEqual -Left $leftItems[$i] -Right $rightItems[$i])) { return $false }
        }
        return $true
    }

    return $Left -ceq $Right
}

function Remove-GraphicsLayoutPatch {
    param(
        [Parameter(Mandatory)][string]$Path,
        [string]$VanillaSourcePath
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
    try {
        $layout = ConvertFrom-BeamFGJsonFile -Path $Path
    } catch {
        return $false
    }
    if (-not (Test-BeamFGJsonProperty -Object $layout -Name 'items')) { return $false }

    $removed = $false
    $categories = @(Get-BeamFGJsonProperty -Object $layout -Name 'items')
    foreach ($category in $categories) {
        if (-not (Test-BeamFGJsonProperty -Object $category -Name 'items')) { continue }
        $groups = @(Get-BeamFGJsonProperty -Object $category -Name 'items')
        foreach ($group in $groups) {
            if (-not (Test-BeamFGJsonProperty -Object $group -Name 'items')) { continue }
            $groupItems = @(Get-BeamFGJsonProperty -Object $group -Name 'items')
            $filtered = [System.Collections.Generic.List[object]]::new()
            $groupChanged = $false
            foreach ($item in $groupItems) {
                if (Test-BeamFGLayoutItem -Item $item) {
                    $removed = $true
                    $groupChanged = $true
                } else {
                    $filtered.Add($item)
                }
            }
            if ($groupChanged) {
                Set-BeamFGJsonProperty -Object $group -Name 'items' -Value $filtered.ToArray()
            }
        }
    }

    if (-not $removed) { return $false }

    if (-not [string]::IsNullOrWhiteSpace($VanillaSourcePath) -and
        (Test-Path -LiteralPath $VanillaSourcePath -PathType Leaf)) {
        try {
            $vanillaLayout = ConvertFrom-BeamFGJsonFile -Path $VanillaSourcePath
            if (Test-BeamFGJsonValueEqual -Left $layout -Right $vanillaLayout) {
                Remove-Item -LiteralPath $Path -Force
                return $true
            }
        } catch {
            # If the vanilla layout cannot be parsed, keep the cleaned override rather than deleting unknown changes.
        }
    }

    Write-JsonFile -Value $layout -Path $Path -Depth 100
    return $true
}

function Remove-ConditionsPatch {
    param(
        [Parameter(Mandatory)][string]$Path,
        [string]$VanillaSourcePath
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
    $content = [System.IO.File]::ReadAllText($Path)
    $original = $content
    $methodNames = @(
        'BeamFGSupportedUpscalerSelected',
        'BeamFGMultiFrameUpscalerSelected',
        'BeamFGFixedMultiplierUpscalerSelected',
        'FrameGenNGSupportedUpscalerSelected',
        'FrameGenNGMultiFrameUpscalerSelected',
        'FrameGenNGFixedMultiplierUpscalerSelected'
    )

    foreach ($methodName in $methodNames) {
        while ($true) {
            $match = [regex]::Match($content, "(?m)(?:^|\r?\n)[ \t]*$([regex]::Escape($methodName))\s*\([^)]*\)\s*\{")
            if (-not $match.Success) { break }

            $braceStart = $match.Index + $match.Length - 1
            $depth = 0
            $endIndex = -1
            $quote = [char]0
            $escaped = $false
            $inLineComment = $false
            $inBlockComment = $false

            for ($i = $braceStart; $i -lt $content.Length; $i++) {
                $ch = $content[$i]
                if ($inLineComment) {
                    if ($ch -eq "`n") { $inLineComment = $false }
                    continue
                }
                if ($inBlockComment) {
                    if ($ch -eq '*' -and ($i + 1) -lt $content.Length -and $content[$i + 1] -eq '/') {
                        $inBlockComment = $false
                        $i++
                    }
                    continue
                }
                if ($quote -ne [char]0) {
                    if ($escaped) {
                        $escaped = $false
                    } elseif ($ch -eq '\') {
                        $escaped = $true
                    } elseif ($ch -eq $quote) {
                        $quote = [char]0
                    }
                    continue
                }

                if ($ch -eq '/' -and ($i + 1) -lt $content.Length) {
                    $next = $content[$i + 1]
                    if ($next -eq '/') { $inLineComment = $true; $i++; continue }
                    if ($next -eq '*') { $inBlockComment = $true; $i++; continue }
                }
                if ($ch -eq '"' -or $ch -eq "'" -or $ch -eq '`') {
                    $quote = $ch
                    continue
                }
                if ($ch -eq '{') {
                    $depth++
                } elseif ($ch -eq '}') {
                    $depth--
                    if ($depth -eq 0) {
                        $endIndex = $i + 1
                        break
                    }
                }
            }

            if ($endIndex -lt 0) { break }

            while ($endIndex -lt $content.Length -and ($content[$endIndex] -eq ' ' -or $content[$endIndex] -eq "`t")) {
                $endIndex++
            }
            if ($endIndex -lt $content.Length -and $content[$endIndex] -eq ',') {
                $endIndex++
            }
            if ($match.Index -eq 0) {
                while ($endIndex -lt $content.Length -and ($content[$endIndex] -eq "`r" -or $content[$endIndex] -eq "`n")) {
                    $endIndex++
                }
            }

            $content = $content.Remove($match.Index, $endIndex - $match.Index)
        }
    }

    if ($content -ceq $original) { return $false }

    if (-not [string]::IsNullOrWhiteSpace($VanillaSourcePath) -and
        (Test-Path -LiteralPath $VanillaSourcePath -PathType Leaf)) {
        $vanillaContent = [System.IO.File]::ReadAllText($VanillaSourcePath)
        $normalizedCleaned = $content.Replace("`r`n", "`n").TrimEnd()
        $normalizedVanilla = $vanillaContent.Replace("`r`n", "`n").TrimEnd()
        if ($normalizedCleaned -ceq $normalizedVanilla) {
            Remove-Item -LiteralPath $Path -Force
            return $true
        }
    }

    [System.IO.File]::WriteAllText($Path, $content, [System.Text.UTF8Encoding]::new($false))
    return $true
}

function Remove-BeamFGSettingsKeys {
    param([Parameter(Mandatory)][string]$SettingsPath)

    $removedAny = $false
    $settingsDir = Split-Path -Parent $SettingsPath
    $candidates = @(
        $SettingsPath,
        (Join-Path $settingsDir 'cloud\settings.json')
    )
    foreach ($candidate in $candidates) {
        if (-not (Test-Path -LiteralPath $candidate -PathType Leaf)) { continue }
        try {
            $settings = ConvertFrom-BeamFGJsonFile -Path $candidate
        } catch {
            continue
        }
        $changed = $false
        foreach ($key in @($script:SettingsEnabledKey, $script:SettingsMultiplierKey, $script:SettingsFramePacerEnabledKey, $script:SettingsFramePacerTargetFpsKey)) {
            if (Test-BeamFGJsonProperty -Object $settings -Name $key) {
                Remove-BeamFGJsonProperty -Object $settings -Name $key
                $changed = $true
                $removedAny = $true
            }
        }
        if ($changed) {
            Write-JsonFile -Value $settings -Path $candidate -Depth 100
        }
    }
    return $removedAny
}

function Remove-EmptyDirectoryChain {
    param(
        [Parameter(Mandatory)][string]$StartPath,
        [Parameter(Mandatory)][string]$StopRoot
    )

    $normalizedStop = [System.IO.Path]::GetFullPath($StopRoot).TrimEnd('\')
    $current = [System.IO.Path]::GetFullPath($StartPath).TrimEnd('\')
    while (-not [string]::IsNullOrWhiteSpace($current) -and
           $current -ne $normalizedStop -and
           (Test-PathUnderRoot -Path $current -Roots @($normalizedStop))) {
        if (-not (Test-Path -LiteralPath $current -PathType Container)) {
            $current = Split-Path -Parent $current
            continue
        }
        $entries = @(Get-ChildItem -LiteralPath $current -Force -ErrorAction SilentlyContinue)
        if ($entries.Count -gt 0) { break }
        Remove-Item -LiteralPath $current -Force
        $current = Split-Path -Parent $current
    }
}

function Invoke-BeamFGPostUninstallScrub {
    param(
        [Parameter(Mandatory)][string]$UserRoot,
        [string]$GameRoot
    )

    $layoutSource = if ([string]::IsNullOrWhiteSpace($GameRoot)) { $null } else { Join-Path $GameRoot 'ui\ui-vue\src\modules\options\runtime\layout.json' }
    $conditionsSource = if ([string]::IsNullOrWhiteSpace($GameRoot)) { $null } else { Join-Path $GameRoot 'ui\ui-vue\src\modules\options\runtime\conditions.js' }

    $layoutTarget = Join-Path $UserRoot 'ui\ui-vue\src\modules\options\runtime\layout.json'
    $conditionsTarget = Join-Path $UserRoot 'ui\ui-vue\src\modules\options\runtime\conditions.js'
    $settingsTarget = Join-Path $UserRoot 'settings\settings.json'
    $hdrTarget = Join-Path $UserRoot 'shaders\common\postFx\hdr\hdrEncode.h.hlsl'
    $lifecycleRoots = @(
        (Join-Path $UserRoot 'mods\unpacked\Beam-FG'),
        (Join-Path $UserRoot 'mods\unpacked\FrameGenNG')
    )
    $shutdownSignal = Join-Path $UserRoot 'temp\frame_generation_shutdown.signal'

    Remove-GraphicsLayoutPatch -Path $layoutTarget -VanillaSourcePath $layoutSource | Out-Null
    Remove-ConditionsPatch -Path $conditionsTarget -VanillaSourcePath $conditionsSource | Out-Null
    Remove-BeamFGSettingsKeys -SettingsPath $settingsTarget | Out-Null

    if (Test-Path -LiteralPath $hdrTarget -PathType Leaf) {
        $hdrContent = [System.IO.File]::ReadAllText($hdrTarget)
        if ($hdrContent.Contains('BeamFGIsHdr10Output') -or $hdrContent.Contains('FrameGenNGIsHdr10Output')) {
            Remove-Item -LiteralPath $hdrTarget -Force
        }
    }
    foreach ($lifecycleRoot in $lifecycleRoots) {
        if (Test-Path -LiteralPath $lifecycleRoot -PathType Container) {
            Remove-Item -LiteralPath $lifecycleRoot -Recurse -Force
        }
    }
    if (Test-Path -LiteralPath $shutdownSignal -PathType Leaf) {
        Remove-Item -LiteralPath $shutdownSignal -Force
    }

    Remove-EmptyDirectoryChain -StartPath (Split-Path -Parent $layoutTarget) -StopRoot $UserRoot
    Remove-EmptyDirectoryChain -StartPath (Split-Path -Parent $hdrTarget) -StopRoot $UserRoot
    Remove-EmptyDirectoryChain -StartPath (Join-Path $UserRoot 'mods\unpacked') -StopRoot $UserRoot
}

function Test-BeamFGNativeBinary {
    param(
        [Parameter(Mandatory)][string]$Path,
        [string]$PackageRoot
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }

    try {
        $versionInfo = [System.Diagnostics.FileVersionInfo]::GetVersionInfo($Path)
        if ($null -ne $versionInfo -and
            ($versionInfo.ProductName -like 'Beam-FG*' -or $versionInfo.ProductName -like 'FrameGenNG*')) {
            return $true
        }
    } catch {
        # Fall back to manifest hash verification when version metadata is unavailable.
    }

    if (-not [string]::IsNullOrWhiteSpace($PackageRoot)) {
        $manifestPath = Join-Path $PackageRoot 'payload\manifest.json'
        if (Test-Path -LiteralPath $manifestPath -PathType Leaf) {
            try {
                $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
                $fileHash = Get-FileSha256 -Path $Path
                foreach ($entry in @($manifest.files)) {
                    if (([string]$entry.sha256).ToLowerInvariant() -eq $fileHash) {
                        return $true
                    }
                }
            } catch {
                # Ignore manifest read failures during ownership checks.
            }
        }
    }
    return $false
}

function Get-BeamFGResidualItems {
    param(
        [Parameter(Mandatory)][string]$GameRoot,
        [Parameter(Mandatory)][string]$UserRoot,
        [string]$PackageRoot
    )

    $items = [System.Collections.Generic.List[object]]::new()
    $gameBin = Join-Path $GameRoot 'Bin64'

    $layoutTarget = Join-Path $UserRoot 'ui\ui-vue\src\modules\options\runtime\layout.json'
    if (Test-Path -LiteralPath $layoutTarget -PathType Leaf) {
        $layoutText = [System.IO.File]::ReadAllText($layoutTarget)
        if ($layoutText.Contains($script:SettingsEnabledKey) -or
            $layoutText.Contains('BeamFGSupportedUpscalerSelected') -or
            $layoutText.Contains('FrameGenNGSupportedUpscalerSelected')) {
            $items.Add([pscustomobject]@{ kind = 'UserUiLayout'; path = $layoutTarget })
        }
    }

    $conditionsTarget = Join-Path $UserRoot 'ui\ui-vue\src\modules\options\runtime\conditions.js'
    if (Test-Path -LiteralPath $conditionsTarget -PathType Leaf) {
        $conditionsText = [System.IO.File]::ReadAllText($conditionsTarget)
        if ($conditionsText.Contains('BeamFGSupportedUpscalerSelected') -or
            $conditionsText.Contains('FrameGenNGSupportedUpscalerSelected')) {
            $items.Add([pscustomobject]@{ kind = 'UserUiConditions'; path = $conditionsTarget })
        }
    }

    $settingsPaths = @(
        (Join-Path $UserRoot 'settings\settings.json'),
        (Join-Path $UserRoot 'settings\cloud\settings.json')
    )
    foreach ($settingsFile in $settingsPaths) {
        if (-not (Test-Path -LiteralPath $settingsFile -PathType Leaf)) { continue }
        try {
            $settingsObj = ConvertFrom-BeamFGJsonFile -Path $settingsFile
            if ((Test-BeamFGJsonProperty -Object $settingsObj -Name $script:SettingsEnabledKey) -or
                (Test-BeamFGJsonProperty -Object $settingsObj -Name $script:SettingsMultiplierKey) -or
                (Test-BeamFGJsonProperty -Object $settingsObj -Name $script:SettingsFramePacerEnabledKey) -or
                (Test-BeamFGJsonProperty -Object $settingsObj -Name $script:SettingsFramePacerTargetFpsKey)) {
                $items.Add([pscustomobject]@{ kind = 'UserSettings'; path = $settingsFile })
            }
        } catch {
            # Ignore unreadable settings files.
        }
    }

    $hdrTarget = Join-Path $UserRoot 'shaders\common\postFx\hdr\hdrEncode.h.hlsl'
    if (Test-Path -LiteralPath $hdrTarget -PathType Leaf) {
        $hdrText = [System.IO.File]::ReadAllText($hdrTarget)
        if ($hdrText.Contains('BeamFGIsHdr10Output') -or $hdrText.Contains('FrameGenNGIsHdr10Output')) {
            $items.Add([pscustomobject]@{ kind = 'UserHdrShader'; path = $hdrTarget })
        }
    }

    foreach ($lifecycleName in @('Beam-FG', 'FrameGenNG')) {
        $lifecycleRoot = Join-Path $UserRoot "mods\unpacked\$lifecycleName"
        if (Test-Path -LiteralPath $lifecycleRoot -PathType Container) {
            $items.Add([pscustomobject]@{ kind = 'UserLifecycleMod'; path = $lifecycleRoot })
        }
    }

    $legacyStatePath = Join-Path $UserRoot 'FrameGenNG\install-state.json'
    if (Test-Path -LiteralPath $legacyStatePath -PathType Leaf) {
        $items.Add([pscustomobject]@{ kind = 'LegacyState'; path = $legacyStatePath })
    }

    foreach ($configName in @('Beam-FG.ini', 'FrameGenNG.ini')) {
        $runtimeIni = Join-Path $gameBin $configName
        if (Test-BeamFGRuntimeConfigFile -Path $runtimeIni) {
            $items.Add([pscustomobject]@{ kind = 'GameConfig'; path = $runtimeIni })
        }
    }

    $engineIni = Join-Path $gameBin 'FGNGEngine.ini'
    if (Test-Path -LiteralPath $engineIni -PathType Leaf) {
        $engineHeader = Get-Content -LiteralPath $engineIni -TotalCount 1
        if ($engineHeader -ceq '; Beam-FG RTX 20/30 compatibility engine configuration.' -or
            $engineHeader -ceq '; FrameGenNG compatibility engine configuration.') {
            $items.Add([pscustomobject]@{ kind = 'GameEngineConfig'; path = $engineIni })
        }
    }

    foreach ($dirCheck in @(
        @{ Name = 'Beam-FG'; PayloadSub = 'payload\Bin64\Beam-FG'; Kind = 'GameRuntimeDir' },
        @{ Name = 'FrameGenNG'; PayloadSub = 'payload\Bin64\Beam-FG'; Kind = 'GameRuntimeDir' },
        @{ Name = 'FGNGEngine'; PayloadSub = 'payload\Bin64\FGNGEngine'; Kind = 'GameEngineDir' }
    )) {
        $targetDir = Join-Path $gameBin $dirCheck.Name
        if (-not (Test-Path -LiteralPath $targetDir -PathType Container)) { continue }
        $ownedDir = $false
        if (-not [string]::IsNullOrWhiteSpace($PackageRoot)) {
            $sourceDir = Join-Path $PackageRoot $dirCheck.PayloadSub
            if (Test-Path -LiteralPath $sourceDir -PathType Container) {
                $ownedDir = Test-InstalledDirectoryContainsExpectedFiles -Path $targetDir -InstalledFiles (
                    Get-DirectoryFileRecords -Path $sourceDir
                )
            }
        }
        if ($ownedDir) {
            $items.Add([pscustomobject]@{ kind = $dirCheck.Kind; path = $targetDir })
        }
    }

    foreach ($binaryName in @('dxgi.dll', 'd3d12.dll')) {
        $binaryPath = Join-Path $gameBin $binaryName
        if (Test-BeamFGNativeBinary -Path $binaryPath -PackageRoot $PackageRoot) {
            $items.Add([pscustomobject]@{ kind = 'GameNativeBinary'; path = $binaryPath })
        }
    }

    $mfgConfig = Join-Path $gameBin 'RTXMFG-Universal.json'
    if (-not [string]::IsNullOrWhiteSpace($PackageRoot)) {
        $payloadMfgConfig = Join-Path $PackageRoot 'payload\Bin64\RTXMFG-Universal.json'
        if ((Test-Path -LiteralPath $mfgConfig -PathType Leaf) -and
            (Test-Path -LiteralPath $payloadMfgConfig -PathType Leaf) -and
            (Get-FileSha256 -Path $mfgConfig) -eq (Get-FileSha256 -Path $payloadMfgConfig)) {
            $items.Add([pscustomobject]@{ kind = 'GameMfgConfig'; path = $mfgConfig })
        }
    }

    foreach ($artifact in @(Get-ChildItem -LiteralPath $gameBin -File -Force -ErrorAction SilentlyContinue | Where-Object {
        $_.Name -eq 'RTXMFG-Universal.status.json' -or $_.Name -match '^RTXMFG-.*\.(log|csv|dmp)$'
    })) {
        $items.Add([pscustomobject]@{ kind = 'GameMfgArtifact'; path = $artifact.FullName })
    }

    foreach ($mfgPluginRel in @('Beam-FG\plugins\Beam-FGMFG.asi', 'FrameGenNG\plugins\FrameGenNGMFG.asi')) {
        $mfgPluginPath = Join-Path $gameBin $mfgPluginRel
        if (Test-BeamFGNativeBinary -Path $mfgPluginPath -PackageRoot $PackageRoot) {
            $items.Add([pscustomobject]@{ kind = 'GameMfgPlugin'; path = $mfgPluginPath })
        }
    }

    $shutdownSignal = Join-Path $UserRoot 'temp\frame_generation_shutdown.signal'
    if (Test-Path -LiteralPath $shutdownSignal -PathType Leaf) {
        $items.Add([pscustomobject]@{ kind = 'UserShutdownSignal'; path = $shutdownSignal })
    }

    return $items.ToArray()
}

function New-BeamFGInstallationPlan {
    param(
        [Parameter(Mandatory)][string]$PackageRoot,
        [Parameter(Mandatory)][string]$GameRoot,
        [Parameter(Mandatory)][string]$UserRoot,
        [Parameter(Mandatory)][ValidateSet('LegacyRTX', 'NativeRTX', 'Universal')][string]$Profile
    )

    $payloadBin = Join-Path $PackageRoot 'payload\Bin64'
    $gameBin = Join-Path $GameRoot 'Bin64'
    $nativeItems = @(
        [pscustomobject]@{ Source = Join-Path $payloadBin 'dxgi.dll'; Destination = Join-Path $gameBin 'dxgi.dll' },
        [pscustomobject]@{ Source = Join-Path $payloadBin 'Beam-FG.ini'; Destination = Join-Path $gameBin 'Beam-FG.ini' },
        [pscustomobject]@{ Source = Join-Path $payloadBin 'Beam-FG'; Destination = Join-Path $gameBin 'Beam-FG' }
    )
    if ($Profile -eq 'NativeRTX') {
        $nativeItems += @(
            [pscustomobject]@{
                Source = Join-Path $payloadBin 'Beam-FGMFG.asi'
                Destination = Join-Path $gameBin 'Beam-FG\plugins\Beam-FGMFG.asi'
            },
            [pscustomobject]@{
                Source = Join-Path $payloadBin 'RTXMFG-Universal.json'
                Destination = Join-Path $gameBin 'RTXMFG-Universal.json'
            }
        )
    } elseif ($Profile -eq 'LegacyRTX') {
        $nativeItems += @(
            [pscustomobject]@{ Source = Join-Path $payloadBin 'd3d12.dll'; Destination = Join-Path $gameBin 'd3d12.dll' },
            [pscustomobject]@{ Source = Join-Path $payloadBin 'FGNGEngine.ini'; Destination = Join-Path $gameBin 'FGNGEngine.ini' },
            [pscustomobject]@{ Source = Join-Path $payloadBin 'FGNGEngine'; Destination = Join-Path $gameBin 'FGNGEngine' }
        )
    }

    $lifecycleRoot = Join-Path $UserRoot 'mods\unpacked\Beam-FG'
    $lifecycleItems = @(
        [pscustomobject]@{
            Source = Join-Path $PackageRoot 'payload\user-mod\scripts\beamFG\modScript.lua'
            Destination = Join-Path $lifecycleRoot 'scripts\beamFG\modScript.lua'
        },
        [pscustomobject]@{
            Source = Join-Path $PackageRoot 'payload\user-mod\lua\ge\extensions\beamFGLifecycle.lua'
            Destination = Join-Path $lifecycleRoot 'lua\ge\extensions\beamFGLifecycle.lua'
        }
    )

    return [pscustomobject][ordered]@{
        NativeItems = $nativeItems
        LifecycleItems = $lifecycleItems
        LayoutSource = Join-Path $GameRoot 'ui\ui-vue\src\modules\options\runtime\layout.json'
        ConditionsSource = Join-Path $GameRoot 'ui\ui-vue\src\modules\options\runtime\conditions.js'
        LayoutTarget = Join-Path $UserRoot 'ui\ui-vue\src\modules\options\runtime\layout.json'
        ConditionsTarget = Join-Path $UserRoot 'ui\ui-vue\src\modules\options\runtime\conditions.js'
        HdrEncoderSource = Join-Path $GameRoot 'shaders\common\postFx\hdr\hdrEncode.h.hlsl'
        HdrEncoderTarget = Join-Path $UserRoot 'shaders\common\postFx\hdr\hdrEncode.h.hlsl'
        SettingsPath = Join-Path $UserRoot 'settings\settings.json'
    }
}

function Test-BeamFGRuntimeConfigFile {
    param([Parameter(Mandatory)][string]$Path)

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
    $firstLine = Get-Content -LiteralPath $Path -TotalCount 1
    return ($firstLine -ceq '; Beam-FG production configuration for BeamNG.drive.') -or
        ($firstLine -ceq '; FrameGenNG production configuration for BeamNG.drive.')
}

function Remove-ValidatedLegacyUpdateResidue {
    param([Parameter(Mandatory)]$Plan)

    foreach ($nativeItem in @($Plan.NativeItems)) {
        $destination = [string]$nativeItem.Destination
        if (-not (Test-Path -LiteralPath $destination)) { continue }

        $name = [System.IO.Path]::GetFileName($destination)
        $isOwnedRuntimeConfig = $name.Equals(
            'Beam-FG.ini',
            [System.StringComparison]::OrdinalIgnoreCase
        ) -and (Test-BeamFGRuntimeConfigFile -Path $destination)
        $isOwnedEngineDirectory = $name.Equals(
            'FGNGEngine',
            [System.StringComparison]::OrdinalIgnoreCase
        ) -and (Test-Path -LiteralPath $destination -PathType Container) -and
            (Test-InstalledDirectoryFiles -Path $destination -InstalledFiles (
                Get-DirectoryFileRecords -Path ([string]$nativeItem.Source)
            ))

        if ($isOwnedRuntimeConfig -or $isOwnedEngineDirectory) {
            Remove-Item -LiteralPath $destination -Recurse -Force
        }
    }
}

function Assert-BeamFGInstallationPlan {
    param([Parameter(Mandatory)]$Plan)

    foreach ($nativeItem in @($Plan.NativeItems)) {
        if (Test-Path -LiteralPath $nativeItem.Destination) {
            throw "A conflicting third-party file already exists: $($nativeItem.Destination). Remove the other graphics mod or restore BeamNG before installing Beam-FG."
        }
    }

    if (Test-Path -LiteralPath $Plan.HdrEncoderTarget) {
        throw "A conflicting HDR shader override already exists: $($Plan.HdrEncoderTarget)"
    }

    $requiredPaths = @($Plan.LayoutSource, $Plan.ConditionsSource, $Plan.HdrEncoderSource, $Plan.SettingsPath) +
        @($Plan.NativeItems.Source) + @($Plan.LifecycleItems.Source)
    foreach ($requiredPath in $requiredPaths) {
        if (-not (Test-Path -LiteralPath $requiredPath)) { throw "Required file not found: $requiredPath" }
    }
}

function Install-BeamFG {
    [CmdletBinding()]
    param(
        [string]$GameRoot,
        [string]$LauncherIni,
        [ValidateSet('Auto', 'LegacyRTX', 'NativeRTX', 'Universal')][string]$Profile = 'Auto',
        [switch]$SkipRestorePoint
    )

    Assert-BeamNGClosed
    $packageRoot = Get-BeamFGPackageRoot
    $gameRootResolved = Resolve-BeamNGGameRoot -GameRoot $GameRoot
    $userRoot = Resolve-BeamNGUserRoot -LauncherIni $LauncherIni
    $payloadManifest = Assert-BeamFGPayloadIntegrity -PackageRoot $packageRoot
    $gameIdentity = Get-BeamNGIdentity -GameRoot $gameRootResolved -LauncherIni $LauncherIni
    $statePath = Get-BeamFGStatePath -UserRoot $userRoot
    if ($null -ne (Read-BeamFGState -UserRoot $userRoot -AllowBackup)) {
        throw 'Beam-FG is already installed. Use Reinstall after BeamNG update or Uninstall.'
    }

    $gpu = Get-BeamFGProfile -Profile $Profile
    $installationPlan = New-BeamFGInstallationPlan -PackageRoot $packageRoot -GameRoot $gameRootResolved -UserRoot $userRoot -Profile $gpu.Profile
    Remove-ValidatedLegacyUpdateResidue -Plan $installationPlan

    if (Test-Path -LiteralPath $installationPlan.HdrEncoderTarget -PathType Leaf) {
        $hdrContent = [System.IO.File]::ReadAllText($installationPlan.HdrEncoderTarget)
        if ($hdrContent.Contains('BeamFGIsHdr10Output') -or $hdrContent.Contains('FrameGenNGIsHdr10Output')) {
            Remove-Item -LiteralPath $installationPlan.HdrEncoderTarget -Force
        }
    }
    if (Test-Path -LiteralPath $installationPlan.LayoutTarget -PathType Leaf) {
        Remove-GraphicsLayoutPatch -Path $installationPlan.LayoutTarget -VanillaSourcePath $installationPlan.LayoutSource | Out-Null
    }
    if (Test-Path -LiteralPath $installationPlan.ConditionsTarget -PathType Leaf) {
        Remove-ConditionsPatch -Path $installationPlan.ConditionsTarget -VanillaSourcePath $installationPlan.ConditionsSource | Out-Null
    }

    Assert-BeamFGInstallationPlan -Plan $installationPlan
    $backupId = (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [Guid]::NewGuid().ToString('N').Substring(0, 8)
    $dataRoot = Get-BeamFGDataRoot -UserRoot $userRoot
    $backupRoot = Join-Path $dataRoot "backups\$backupId"
    $redundantStatePath = Join-Path $backupRoot 'installation-state.json'

    $nativeItems = @($installationPlan.NativeItems)
    $lifecycleTargets = @($installationPlan.LifecycleItems)
    $layoutSource = [string]$installationPlan.LayoutSource
    $conditionsSource = [string]$installationPlan.ConditionsSource
    $layoutTarget = [string]$installationPlan.LayoutTarget
    $conditionsTarget = [string]$installationPlan.ConditionsTarget
    $hdrEncoderSource = [string]$installationPlan.HdrEncoderSource
    $hdrEncoderTarget = [string]$installationPlan.HdrEncoderTarget
    $settingsPath = [string]$installationPlan.SettingsPath
    if (-not $SkipRestorePoint) {
        New-BeamFGRestorePoint -UserRoot $userRoot -Reason 'before-install' -GameRoot $gameRootResolved -LauncherIni $LauncherIni | Out-Null
    }
    New-Item -ItemType Directory -Path $backupRoot -Force | Out-Null

    $targets = [System.Collections.Generic.List[object]]::new()
    $settingsState = $null
    try {
        $index = 0
        foreach ($item in $nativeItems) {
            $targets.Add((Copy-TargetWithBackup -Source $item.Source -Destination $item.Destination -BackupRoot $backupRoot -Index $index))
            $index++
        }

        $hdrEncoderRecord = Backup-WritableTarget -Destination $hdrEncoderTarget -BackupRoot $backupRoot -Index $index
        $targets.Add($hdrEncoderRecord); $index++
        $patchedHdrEncoder = Get-HdrEncoderPatch -SourcePath $hdrEncoderSource
        New-Item -ItemType Directory -Path (Split-Path -Parent $hdrEncoderTarget) -Force | Out-Null
        [System.IO.File]::WriteAllText($hdrEncoderTarget, $patchedHdrEncoder, [System.Text.UTF8Encoding]::new($false))
        $hdrEncoderRecord.installedSha256 = Get-PathSha256 -Path $hdrEncoderTarget

        $layoutRecord = Backup-WritableTarget -Destination $layoutTarget -BackupRoot $backupRoot -Index $index
        $targets.Add($layoutRecord); $index++
        $layoutBase = if (Test-Path -LiteralPath $layoutTarget -PathType Leaf) { $layoutTarget } else { $layoutSource }
        $patchedLayout = Get-GraphicsLayoutPatch -SourcePath $layoutBase -UserRoot $userRoot
        Write-JsonFile -Value $patchedLayout -Path $layoutTarget -Depth 100
        $layoutRecord.installedSha256 = Get-PathSha256 -Path $layoutTarget

        $conditionsRecord = Backup-WritableTarget -Destination $conditionsTarget -BackupRoot $backupRoot -Index $index
        $targets.Add($conditionsRecord); $index++
        New-Item -ItemType Directory -Path (Split-Path -Parent $conditionsTarget) -Force | Out-Null
        $conditionsBase = if (Test-Path -LiteralPath $conditionsTarget -PathType Leaf) { $conditionsTarget } else { $conditionsSource }
        [System.IO.File]::WriteAllText($conditionsTarget, (Get-ConditionsPatch -SourcePath $conditionsBase -Profile $gpu.Profile), [System.Text.UTF8Encoding]::new($false))
        $conditionsRecord.installedSha256 = Get-PathSha256 -Path $conditionsTarget

        foreach ($item in $lifecycleTargets) {
            $targets.Add((Copy-TargetWithBackup -Source $item.Source -Destination $item.Destination -BackupRoot $backupRoot -Index $index))
            $index++
        }

        $settings = ConvertFrom-BeamFGJsonFile -Path $settingsPath
        $settingsState = @(
            (Get-OriginalSettingState -Settings $settings -Name $script:SettingsEnabledKey)
            (Get-OriginalSettingState -Settings $settings -Name $script:SettingsMultiplierKey)
            (Get-OriginalSettingState -Settings $settings -Name $script:SettingsFramePacerEnabledKey)
            (Get-OriginalSettingState -Settings $settings -Name $script:SettingsFramePacerTargetFpsKey)
        )
        Set-BeamFGJsonProperty -Object $settings -Name $script:SettingsEnabledKey -Value $false
        Set-BeamFGJsonProperty -Object $settings -Name $script:SettingsMultiplierKey -Value 2
        Set-BeamFGJsonProperty -Object $settings -Name $script:SettingsFramePacerEnabledKey -Value $false
        Set-BeamFGJsonProperty -Object $settings -Name $script:SettingsFramePacerTargetFpsKey -Value 60
        Write-JsonFile -Value $settings -Path $settingsPath -Depth 100
        Clear-BeamNGShaderCache -UserRoot $userRoot

        $state = [pscustomobject][ordered]@{
            schemaVersion = 4
            product = $script:ProductName
            version = Get-BeamFGVersion
            installedAt = (Get-Date).ToString('o')
            gameRoot = $gameRootResolved
            userRoot = $userRoot
            gpu = [string]$gpu.Gpu
            profile = [string]$gpu.Profile
            gameIdentity = $gameIdentity
            gameUiSources = [pscustomobject][ordered]@{
                layoutSha256 = Get-FileSha256 -Path $layoutSource
                conditionsSha256 = Get-FileSha256 -Path $conditionsSource
            }
            payloadManifestSha256 = Get-FileSha256 -Path (Join-Path $packageRoot 'payload\manifest.json')
            backupRoot = $backupRoot
            targets = $targets.ToArray()
            settingsPath = $settingsPath
            settings = $settingsState
        }
        Write-JsonFile -Value $state -Path $redundantStatePath -Depth 30
        Write-JsonFile -Value $state -Path $statePath -Depth 30
        Invoke-BeamFGTechnicalBackupRetention -UserRoot $userRoot -ActiveBackupRoot $backupRoot
        return $state
    } catch {
        $installError = $_.Exception.Message
        $rollbackError = $null
        try {
            $reverseTargets = @($targets.ToArray())
            [array]::Reverse($reverseTargets)
            foreach ($target in $reverseTargets) {
                Restore-TrackedTarget -Target $target -BackupRoot $backupRoot -AllowedRoots @($gameRootResolved, $userRoot) -GameRoot $gameRootResolved
            }
            if ($null -ne $settingsState -and (Test-Path -LiteralPath $settingsPath -PathType Leaf)) {
                $settings = ConvertFrom-BeamFGJsonFile -Path $settingsPath
                foreach ($entry in $settingsState) { Restore-SettingState -Settings $settings -State $entry }
                Write-JsonFile -Value $settings -Path $settingsPath -Depth 100
            }
        } catch { $rollbackError = $_.Exception.Message }
        if ($null -ne $rollbackError) {
            throw "Installation stopped: $installError. Rollback also failed: $rollbackError"
        }
        if (Test-Path -LiteralPath $redundantStatePath -PathType Leaf) { Remove-Item -LiteralPath $redundantStatePath -Force }
        throw $installError
    }
}

function Uninstall-BeamFG {
    [CmdletBinding()]
    param([string]$GameRoot, [string]$LauncherIni, [switch]$SkipRestorePoint)

    Assert-BeamNGClosed
    $packageRoot = Get-BeamFGPackageRoot
    $gameRootResolved = Resolve-BeamNGGameRoot -GameRoot $GameRoot
    $userRoot = Resolve-BeamNGUserRoot -LauncherIni $LauncherIni
    $statePath = Get-BeamFGStatePath -UserRoot $userRoot
    $stateRecord = Read-BeamFGState -UserRoot $userRoot -AllowBackup
    if ($null -eq $stateRecord) {
        $residue = @(Get-BeamFGResidualItems -GameRoot $gameRootResolved -UserRoot $userRoot -PackageRoot $packageRoot)
        if ($residue.Count -eq 0) {
            throw 'No Beam-FG installation state or leftover files were found.'
        }
        if (-not $SkipRestorePoint) {
            New-BeamFGRestorePoint -UserRoot $userRoot -Reason 'before-uninstall' -GameRoot $gameRootResolved -LauncherIni $LauncherIni | Out-Null
        }

        $removedItems = [System.Collections.Generic.List[string]]::new()
        $gameBin = Join-Path $gameRootResolved 'Bin64'
        $legacyDataRoot = Join-Path $userRoot 'FrameGenNG'
        foreach ($entry in $residue) {
            if ($entry.kind -in @('GameConfig', 'GameEngineConfig', 'GameRuntimeDir', 'GameEngineDir', 'GameNativeBinary', 'GameMfgConfig', 'GameMfgArtifact', 'GameMfgPlugin')) {
                $targetPath = [string]$entry.path
                if ((Test-PathUnderRoot -Path $targetPath -Roots @($gameBin)) -and (Test-Path -LiteralPath $targetPath)) {
                    Remove-Item -LiteralPath $targetPath -Recurse -Force
                    $removedItems.Add($targetPath)
                }
            } elseif ($entry.kind -eq 'LegacyState') {
                $targetPath = [string]$entry.path
                if ((Test-PathUnderRoot -Path $targetPath -Roots @($legacyDataRoot)) -and (Test-Path -LiteralPath $targetPath)) {
                    Remove-Item -LiteralPath $targetPath -Force
                    $removedItems.Add($targetPath)
                }
            }
        }

        Invoke-BeamFGPostUninstallScrub -UserRoot $userRoot -GameRoot $gameRootResolved
        foreach ($entry in $residue) {
            if ($entry.kind -in @('UserUiLayout', 'UserUiConditions', 'UserSettings', 'UserHdrShader', 'UserLifecycleMod', 'UserShutdownSignal')) {
                $removedItems.Add([string]$entry.path)
            }
        }
        Clear-BeamNGShaderCache -UserRoot $userRoot

        return [pscustomobject][ordered]@{
            restored = $true
            residualCleanup = $true
            removedItems = $removedItems.ToArray()
            profile = $null
            backupKept = $null
            recoveryCreated = $null
            archivedState = $null
            stateRecoveredFromBackup = $false
        }
    }
    $state = $stateRecord.state
    if ([string]$state.product -notin @($script:ProductName, $script:LegacyProductName)) { throw 'The installation state does not belong to Beam-FG.' }
    if ([System.IO.Path]::GetFullPath([string]$state.gameRoot).TrimEnd('\') -ne $gameRootResolved) {
        throw "The recorded installation belongs to a different BeamNG folder: $($state.gameRoot)"
    }
    $recordedUserRoot = [System.IO.Path]::GetFullPath([string]$state.userRoot).TrimEnd('\')
    if (-not $SkipRestorePoint) {
        New-BeamFGRestorePoint -UserRoot $userRoot -Reason 'before-uninstall' -GameRoot $gameRootResolved -LauncherIni $LauncherIni | Out-Null
    }

    $dataRoot = Get-BeamFGDataRoot -UserRoot $userRoot
    $legacyDataRoot = Join-Path $userRoot 'FrameGenNG'
    $backupRoot = [System.IO.Path]::GetFullPath([string]$state.backupRoot).TrimEnd('\')
    if (-not (Test-PathUnderRoot -Path $backupRoot -Roots @($dataRoot, $legacyDataRoot))) {
        throw "The recorded backup folder is outside the Beam-FG data folder: $backupRoot"
    }
    Assert-TrackedTargetBackupsAvailable -Targets @($state.targets) -BackupRoot $backupRoot

    $allowedRoots = [System.Collections.Generic.List[string]]::new()
    $allowedRoots.Add($gameRootResolved)
    $allowedRoots.Add($userRoot)
    if (-not [string]::IsNullOrWhiteSpace($recordedUserRoot) -and
        $recordedUserRoot -ne $userRoot -and
        (Test-Path -LiteralPath $recordedUserRoot -PathType Container)) {
        $allowedRoots.Add($recordedUserRoot)
    }

    $recoveryId = (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [Guid]::NewGuid().ToString('N').Substring(0, 8)
    $recoveryRoot = Join-Path $dataRoot "recovery-before-uninstall-$recoveryId"
    $reverseTargets = @($state.targets)
    [array]::Reverse($reverseTargets)
    foreach ($target in $reverseTargets) {
        $destination = [System.IO.Path]::GetFullPath([string]$target.destination)
        if (-not (Test-PathUnderRoot -Path $destination -Roots $allowedRoots.ToArray())) {
            continue
        }
        Restore-TrackedTarget -Target $target -BackupRoot $backupRoot -AllowedRoots $allowedRoots.ToArray() -RecoveryRoot $recoveryRoot -GameRoot $gameRootResolved
    }

    $mfgPluginDestinations = @(
        (Join-Path $gameRootResolved 'Bin64\Beam-FG\plugins\Beam-FGMFG.asi'),
        (Join-Path $gameRootResolved 'Bin64\FrameGenNG\plugins\FrameGenNGMFG.asi')
    )
    $installedMfgPlugin = @($state.targets | Where-Object {
        $targetDest = [System.IO.Path]::GetFullPath([string]$_.destination)
        @($mfgPluginDestinations | Where-Object {
            $targetDest.Equals([System.IO.Path]::GetFullPath($_), [System.StringComparison]::OrdinalIgnoreCase)
        }).Count -gt 0
    }).Count -gt 0
    if ($installedMfgPlugin) {
        $gameBin = Join-Path $gameRootResolved 'Bin64'
        foreach ($artifact in @(Get-ChildItem -LiteralPath $gameBin -File -Force -ErrorAction SilentlyContinue | Where-Object {
            $_.Name -eq 'RTXMFG-Universal.status.json' -or
            $_.Name -match '^RTXMFG-.*\.(log|csv|dmp)$'
        })) {
            if (Test-PathUnderRoot -Path $artifact.FullName -Roots @($gameBin)) {
                Remove-Item -LiteralPath $artifact.FullName -Force
            }
        }
    }

    $settingsPath = [string]$state.settingsPath
    if ((Test-PathUnderRoot -Path $settingsPath -Roots $allowedRoots.ToArray()) -and
        (Test-Path -LiteralPath $settingsPath -PathType Leaf)) {
        $settings = ConvertFrom-BeamFGJsonFile -Path $settingsPath
        foreach ($entry in @($state.settings)) { Restore-SettingState -Settings $settings -State $entry }
        Write-JsonFile -Value $settings -Path $settingsPath -Depth 100
    }

    Invoke-BeamFGPostUninstallScrub -UserRoot $userRoot -GameRoot $gameRootResolved
    if (-not [string]::IsNullOrWhiteSpace($recordedUserRoot) -and
        $recordedUserRoot -ne $userRoot -and
        (Test-Path -LiteralPath $recordedUserRoot -PathType Container)) {
        Invoke-BeamFGPostUninstallScrub -UserRoot $recordedUserRoot -GameRoot $gameRootResolved
    }
    Clear-BeamNGShaderCache -UserRoot $userRoot

    $archiveState = Join-Path (Split-Path -Parent $statePath) ("uninstalled-state-" + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.json')
    New-Item -ItemType Directory -Path (Split-Path -Parent $archiveState) -Force | Out-Null
    Copy-Item -LiteralPath ([string]$stateRecord.path) -Destination $archiveState -Force
    if (Test-Path -LiteralPath $statePath -PathType Leaf) { Remove-Item -LiteralPath $statePath -Force }
    $recordedStatePath = [string]$stateRecord.path
    if ((Test-PathUnderRoot -Path $recordedStatePath -Roots @($legacyDataRoot)) -and
        (Test-Path -LiteralPath $recordedStatePath -PathType Leaf)) {
        Remove-Item -LiteralPath $recordedStatePath -Force
    }
    $redundantStatePath = Join-Path $backupRoot 'installation-state.json'
    if (Test-Path -LiteralPath $redundantStatePath -PathType Leaf) { Remove-Item -LiteralPath $redundantStatePath -Force }
    Invoke-BeamFGTechnicalBackupRetention -UserRoot $userRoot
    return [pscustomobject][ordered]@{
        restored = $true
        residualCleanup = $false
        profile = [string]$state.profile
        backupKept = [string]$state.backupRoot
        recoveryCreated = if (Test-Path -LiteralPath $recoveryRoot) { $recoveryRoot } else { $null }
        archivedState = $archiveState
        stateRecoveredFromBackup = [bool]$stateRecord.recovered
    }
}

function Reinstall-BeamFG {
    [CmdletBinding()]
    param(
        [string]$GameRoot,
        [string]$LauncherIni,
        [ValidateSet('Keep', 'Auto', 'LegacyRTX', 'NativeRTX', 'Universal')][string]$Profile = 'Keep'
    )

    Assert-BeamNGClosed
    $gameRootResolved = Resolve-BeamNGGameRoot -GameRoot $GameRoot
    $userRoot = Resolve-BeamNGUserRoot -LauncherIni $LauncherIni
    $stateRecord = Read-BeamFGState -UserRoot $userRoot -AllowBackup
    if ($null -eq $stateRecord) {
        throw 'Beam-FG is not installed. Use Install.'
    }
    $state = $stateRecord.state
    $targetProfile = if ($Profile -eq 'Keep') { [string]$state.profile } else { $Profile }
    $readSettingsPath = if (-not [string]::IsNullOrWhiteSpace([string]$state.settingsPath) -and (Test-Path -LiteralPath ([string]$state.settingsPath) -PathType Leaf)) {
        [string]$state.settingsPath
    } else {
        Join-Path $userRoot 'settings\settings.json'
    }
    $settings = ConvertFrom-BeamFGJsonFile -Path $readSettingsPath
    $enabled = if (Test-BeamFGJsonProperty -Object $settings -Name $script:SettingsEnabledKey) { [bool](Get-BeamFGJsonProperty -Object $settings -Name $script:SettingsEnabledKey) } else { $false }
    $multiplier = if (Test-BeamFGJsonProperty -Object $settings -Name $script:SettingsMultiplierKey) { [int](Get-BeamFGJsonProperty -Object $settings -Name $script:SettingsMultiplierKey) } else { 2 }
    $pacerEnabled = if (Test-BeamFGJsonProperty -Object $settings -Name $script:SettingsFramePacerEnabledKey) { [bool](Get-BeamFGJsonProperty -Object $settings -Name $script:SettingsFramePacerEnabledKey) } else { $false }
    $pacerTargetFps = if (Test-BeamFGJsonProperty -Object $settings -Name $script:SettingsFramePacerTargetFpsKey) { [int](Get-BeamFGJsonProperty -Object $settings -Name $script:SettingsFramePacerTargetFpsKey) } else { 60 }
    New-BeamFGRestorePoint -UserRoot $userRoot -Reason 'before-reinstall' -GameRoot $gameRootResolved -LauncherIni $LauncherIni | Out-Null
    Uninstall-BeamFG -GameRoot $gameRootResolved -LauncherIni $LauncherIni -SkipRestorePoint | Out-Null
    $installationState = Install-BeamFG -GameRoot $gameRootResolved -LauncherIni $LauncherIni -Profile $targetProfile -SkipRestorePoint
    $writeSettingsPath = [string]$installationState.settingsPath
    $settings = ConvertFrom-BeamFGJsonFile -Path $writeSettingsPath
    Set-BeamFGJsonProperty -Object $settings -Name $script:SettingsEnabledKey -Value $enabled
    Set-BeamFGJsonProperty -Object $settings -Name $script:SettingsMultiplierKey -Value $multiplier
    Set-BeamFGJsonProperty -Object $settings -Name $script:SettingsFramePacerEnabledKey -Value $pacerEnabled
    Set-BeamFGJsonProperty -Object $settings -Name $script:SettingsFramePacerTargetFpsKey -Value $pacerTargetFps
    Write-JsonFile -Value $settings -Path $writeSettingsPath -Depth 100
    return $installationState
}

function Get-BeamFGStatus {
    [CmdletBinding()]
    param([string]$GameRoot, [string]$LauncherIni)

    $packageRoot = Get-BeamFGPackageRoot
    $gameRootResolved = Resolve-BeamNGGameRoot -GameRoot $GameRoot
    $userRoot = Resolve-BeamNGUserRoot -LauncherIni $LauncherIni
    $statePath = Get-BeamFGStatePath -UserRoot $userRoot
    $stateRecord = Read-BeamFGState -UserRoot $userRoot -AllowBackup
    if ($null -eq $stateRecord) {
        $residue = @(Get-BeamFGResidualItems -GameRoot $gameRootResolved -UserRoot $userRoot -PackageRoot $packageRoot)
        $hasResidue = $residue.Count -gt 0
        return [pscustomobject][ordered]@{
            installed = $false
            hasResidue = $hasResidue
            residualItems = $residue
            version = Get-BeamFGVersion
            gameRoot = $gameRootResolved
            userRoot = $userRoot
            message = if ($hasResidue) {
                "Leftover Beam-FG files or menu entries detected ($($residue.Count) item(s)). Select Uninstall to clean them up."
            } else {
                'Beam-FG is not installed.'
            }
        }
    }

    $state = $stateRecord.state
    $runtimeConfigReference = Join-Path (Get-BeamFGPackageRoot) 'payload\Bin64\Beam-FG.ini'
    $checks = foreach ($target in @($state.targets)) {
        $destination = [string]$target.destination
        $exists = Test-Path -LiteralPath $destination
        $currentHash = if ($exists) { Get-PathSha256 -Path $destination } else { $null }
        $isRuntimeConfig = [System.IO.Path]::GetFileName($destination).Equals(
            'Beam-FG.ini',
            [System.StringComparison]::OrdinalIgnoreCase
        )
        $hasInstalledFileRecords = $target.PSObject.Properties.Name -contains 'installedFiles' -and
            $null -ne $target.installedFiles
        $matchesInstalled = if (-not $exists) {
            $false
        } elseif ($isRuntimeConfig -and (Test-Path -LiteralPath $runtimeConfigReference -PathType Leaf)) {
            Test-IniSemanticMatch -Path $destination -ReferencePath $runtimeConfigReference
        } elseif ([bool]$target.isDirectory -and $hasInstalledFileRecords) {
            $normalizedDir = [System.IO.Path]::GetFullPath($destination).TrimEnd('\')
            $nestedTargets = @(foreach ($otherTarget in @($state.targets)) {
                $otherDest = [System.IO.Path]::GetFullPath([string]$otherTarget.destination).TrimEnd('\')
                if ($otherDest.Length -gt $normalizedDir.Length -and
                    $otherDest.StartsWith($normalizedDir + '\', [System.StringComparison]::OrdinalIgnoreCase)) {
                    $otherDest.Substring($normalizedDir.Length + 1).Replace('\', '/')
                }
            })
            Test-InstalledDirectoryFiles -Path $destination -InstalledFiles $target.installedFiles -ExcludedRelativePaths $nestedTargets
        } else {
            $currentHash -eq [string]$target.installedSha256
        }
        [pscustomobject][ordered]@{
            destination = $destination
            exists = $exists
            matchesInstalled = $matchesInstalled
            currentSha256 = $currentHash
            installedSha256 = [string]$target.installedSha256
        }
    }
    $healthy = @($checks | Where-Object { -not $_.matchesInstalled }).Count -eq 0
    return [pscustomobject][ordered]@{
        installed = $true
        healthy = $healthy
        version = [string]$state.version
        profile = [string]$state.profile
        gpu = if ($state.PSObject.Properties.Name -contains 'gpu') { [string]$state.gpu } else { $null }
        gameRoot = $gameRootResolved
        userRoot = $userRoot
        checks = @($checks)
        statePath = [string]$stateRecord.path
        primaryStatePath = $statePath
        stateRecoveredFromBackup = [bool]$stateRecord.recovered
        actionRequired = if ([bool]$stateRecord.recovered) { 'Reinstall Beam-FG to recreate the primary installation state.' } else { $null }
    }
}

Export-ModuleMember -Function @(
    'Install-BeamFG',
    'Uninstall-BeamFG',
    'Reinstall-BeamFG',
    'Get-BeamFGStatus',
    'Resolve-BeamNGGameRoot',
    'Resolve-BeamNGUserRoot',
    'Get-BeamFGProfile',
    'Get-BeamFGVersion',
    'Get-BeamFGRestorePoints',
    'New-BeamFGRestorePoint',
    'Remove-BeamFGRestorePoint'
)

