# windows/lib/Presets.ps1 - Load, validate, and emit DATUM block-template presets
# from shared config/template-presets/*.json (identical invariants to lib/presets.sh).
# Compatible with Windows PowerShell 5.1+ and PowerShell 7+. Safe to dot-source.

if ($script:_ArcLibPresetsLoaded -eq $true) {
    return
}
$script:_ArcLibPresetsLoaded = $true

$script:ArcDefaultTemplatePreset = 'arc-standard'
$script:ArcPresetIds = @('arc-standard', 'core-default', 'knots-filtered', 'max-fees')
$script:ArcPresetAllowedKeys = @(
    'corepolicy', 'datacarrier', 'datacarriersize', 'datacarriercost', 'datacarrierfullcount',
    'acceptnonstddatacarrier', 'permitbaredatacarrier', 'permitbarepubkey', 'permitbaremultisig',
    'rejectparasites', 'rejecttokens', 'rejectdeadbranches', 'rejectbpub', 'subdustfeepenalty',
    'acceptnonstdtxn', 'minrelaytxfee', 'blockmintxfee', 'incrementalrelayfee',
    'blockmaxweight', 'blockreservedweight'
)

function Get-ArcPresetDir {
    param(
        [string]$ConfigDir = '',
        [string]$RepoRoot = ''
    )

    if (-not [string]::IsNullOrEmpty($env:ARC_PRESET_DIR) -and (Test-Path -LiteralPath $env:ARC_PRESET_DIR -PathType Container)) {
        return $env:ARC_PRESET_DIR
    }

    $candidates = @()
    if (-not [string]::IsNullOrEmpty($ConfigDir)) {
        $candidates += (Join-Path $ConfigDir 'config\template-presets')
        $candidates += (Join-Path $ConfigDir 'template-presets')
    }
    if (-not [string]::IsNullOrEmpty($RepoRoot)) {
        $candidates += (Join-Path $RepoRoot 'config\template-presets')
    }
    if (-not [string]::IsNullOrEmpty($PSScriptRoot)) {
        $candidates += (Join-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) 'config\template-presets')
    }

    foreach ($cand in $candidates) {
        if (-not [string]::IsNullOrEmpty($cand) -and (Test-Path -LiteralPath $cand -PathType Container)) {
            return $cand
        }
    }

    if (Get-Command Write-ArcEmbeddedPresets -ErrorAction SilentlyContinue) {
        return 'embedded'
    }
    return $null
}

function Get-ArcPresetFile {
    param(
        [Parameter(Mandatory = $true)]
        [string]$PresetId,
        [string]$ConfigDir = '',
        [string]$RepoRoot = ''
    )

    if ($script:ArcPresetIds -notcontains $PresetId) {
        return $null
    }

    $dir = Get-ArcPresetDir -ConfigDir $ConfigDir -RepoRoot $RepoRoot
    if ([string]::IsNullOrEmpty($dir)) {
        return $null
    }

    if ($dir -eq 'embedded') {
        $dir = Join-Path ([System.IO.Path]::GetTempPath()) ("arcxbt-presets-" + $PID)
        Write-ArcEmbeddedPresets -DestDir $dir | Out-Null
    }

    $file = Join-Path $dir "$PresetId.json"
    if (Test-Path -LiteralPath $file -PathType Leaf) {
        return $file
    }
    return $null
}

function Test-ArcPresetFile {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    if ([string]::IsNullOrEmpty($Path) -or (-not (Test-Path -LiteralPath $Path -PathType Leaf))) {
        [Console]::Error.WriteLine("Template preset file is missing: $Path")
        return $false
    }

    try {
        $raw = [System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)
        $obj = $raw | ConvertFrom-Json
    } catch {
        [Console]::Error.WriteLine("Template preset file is not valid JSON: $Path")
        return $false
    }

    if ($obj.schema_version -ne 1) {
        [Console]::Error.WriteLine('Template preset schema_version must be 1.')
        return $false
    }
    if ([string]::IsNullOrEmpty([string]$obj.id)) {
        [Console]::Error.WriteLine('Template preset id is missing.')
        return $false
    }
    if ($null -eq $obj.bitcoin_conf) {
        [Console]::Error.WriteLine('Template preset bitcoin_conf section is missing.')
        return $false
    }

    $bcProps = @{}
    foreach ($p in $obj.bitcoin_conf.PSObject.Properties) {
        if ($script:ArcPresetAllowedKeys -notcontains $p.Name) {
            [Console]::Error.WriteLine("Template preset contains unsupported bitcoin.conf key: $($p.Name)")
            return $false
        }
        $bcProps[$p.Name] = [string]$p.Value
    }

    if ($bcProps['blockmaxweight'] -ne '785000') {
        [Console]::Error.WriteLine('Template preset must set blockmaxweight=785000.')
        return $false
    }
    if ($bcProps['blockreservedweight'] -ne '66000') {
        [Console]::Error.WriteLine('Template preset must set blockreservedweight=66000.')
        return $false
    }
    if ($bcProps.ContainsKey('datacarriersize') -and (-not [string]::IsNullOrEmpty($bcProps['datacarriersize']))) {
        $dcVal = -1
        if (-not [int]::TryParse($bcProps['datacarriersize'], [ref]$dcVal) -or $dcVal -lt 0) {
            [Console]::Error.WriteLine('datacarriersize must be an integer from 0 to 83.')
            return $false
        }
        if ($dcVal -gt 83) {
            [Console]::Error.WriteLine('Knots 29.4.3 caps datacarriersize at 83.')
            return $false
        }
    }

    return $true
}

function Resolve-ArcPreset {
    param(
        [string]$PresetId = 'arc-standard',
        [string]$CustomFile = '',
        [string]$ConfigDir = '',
        [string]$RepoRoot = ''
    )

    if ([string]::IsNullOrEmpty($PresetId)) {
        $PresetId = $script:ArcDefaultTemplatePreset
    }

    $file = $null
    if ($PresetId -eq 'custom') {
        if ([string]::IsNullOrEmpty($CustomFile)) {
            [Console]::Error.WriteLine('Custom template preset requires --template-config <path>.')
            return $null
        }
        $file = $CustomFile
    } else {
        $file = Get-ArcPresetFile -PresetId $PresetId -ConfigDir $ConfigDir -RepoRoot $RepoRoot
        if ([string]::IsNullOrEmpty($file)) {
            [Console]::Error.WriteLine("Unknown template preset: $PresetId")
            [Console]::Error.WriteLine('Use arc-standard, core-default, knots-filtered, max-fees, or custom.')
            return $null
        }
    }

    if (-not (Test-ArcPresetFile -Path $file)) {
        return $null
    }

    $obj = ([System.IO.File]::ReadAllText($file, [System.Text.Encoding]::UTF8)) | ConvertFrom-Json
    $name = [string]$obj.name
    if ([string]::IsNullOrEmpty($name)) { $name = $PresetId }

    return [PSCustomObject]@{
        Id          = $PresetId
        Name        = $name
        Description = [string]$obj.description
        File        = $file
        BitcoinConf = $obj.bitcoin_conf
    }
}

function Format-ArcPresetConf {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,
        [string]$PresetId = '',
        [string]$PresetName = ''
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return $null
    }

    $obj = ([System.IO.File]::ReadAllText($Path, [System.Text.Encoding]::UTF8)) | ConvertFrom-Json
    $id = if (-not [string]::IsNullOrEmpty($PresetId)) { $PresetId } else { [string]$obj.id }
    $name = if (-not [string]::IsNullOrEmpty($PresetName)) { $PresetName } else { [string]$obj.name }

    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add('')
    $lines.Add("# --- BEGIN TEMPLATE PRESET $id ---")
    $lines.Add("# $name")

    $map = @{}
    foreach ($p in $obj.bitcoin_conf.PSObject.Properties) {
        $map[$p.Name] = [string]$p.Value
    }
    foreach ($key in $script:ArcPresetAllowedKeys) {
        if ($map.ContainsKey($key) -and (-not [string]::IsNullOrEmpty($map[$key]))) {
            $lines.Add("$key=$($map[$key])")
        }
    }
    $lines.Add('# --- END TEMPLATE PRESET ---')
    return ($lines -join "`n")
}

function Get-ArcPresetList {
    param(
        [string]$ConfigDir = '',
        [string]$RepoRoot = ''
    )

    $rows = @()
    foreach ($presetKey in $script:ArcPresetIds) {
        $file = Get-ArcPresetFile -PresetId $presetKey -ConfigDir $ConfigDir -RepoRoot $RepoRoot
        if ([string]::IsNullOrEmpty($file)) { continue }
        $obj = ([System.IO.File]::ReadAllText($file, [System.Text.Encoding]::UTF8)) | ConvertFrom-Json
        $rows += [PSCustomObject]@{
            Id          = $presetKey
            Name        = [string]$obj.name
            Description = [string]$obj.description
        }
    }
    return $rows
}

function Show-ArcPreset {
    param(
        [Parameter(Mandatory = $true)]
        [string]$PresetId,
        [string]$CustomFile = '',
        [string]$ConfigDir = '',
        [string]$RepoRoot = ''
    )

    $resolved = Resolve-ArcPreset -PresetId $PresetId -CustomFile $CustomFile -ConfigDir $ConfigDir -RepoRoot $RepoRoot
    if ($null -eq $resolved) { return $null }

    $conf = Format-ArcPresetConf -Path $resolved.File -PresetId $resolved.Id -PresetName $resolved.Name
    return "id: $($resolved.Id)`nname: $($resolved.Name)`ndescription: $($resolved.Description)`n$conf"
}
