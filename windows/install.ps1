# windows/install.ps1 - Sovereign XBT (Blake2b) Bitcoin Knots 29.4.3+ & ratum-gateway
# native Windows 10/11 (x86_64) installer for Arc Mining Pool.
# Repository: https://github.com/buildquietly11/arc-node-installer
# Compatible with stock Windows PowerShell 5.1+ and PowerShell 7+ (zero WSL2, zero UAC).

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:ArcBundleVersion = 'dev'

function Get-ArcInstallerScriptPath {
    if (-not [string]::IsNullOrEmpty($PSCommandPath) -and (Test-Path -LiteralPath $PSCommandPath -PathType Leaf)) {
        return $PSCommandPath
    }
    if ($MyInvocation -and $MyInvocation.MyCommand -and -not [string]::IsNullOrEmpty($MyInvocation.MyCommand.Path)) {
        return $MyInvocation.MyCommand.Path
    }
    return ''
}

$script:ArcSelfPath = Get-ArcInstallerScriptPath
$script:ArcScriptDir = if (-not [string]::IsNullOrEmpty($script:ArcSelfPath)) {
    Split-Path -Path $script:ArcSelfPath -Parent
} else {
    ''
}
$script:ArcRepoRoot = if (-not [string]::IsNullOrEmpty($script:ArcScriptDir)) {
    $parent = Split-Path -Path $script:ArcScriptDir -Parent
    if ($parent -and (Test-Path -LiteralPath (Join-Path $parent 'config\pools.json') -PathType Leaf)) {
        $parent
    } elseif (Test-Path -LiteralPath (Join-Path $script:ArcScriptDir 'config\pools.json') -PathType Leaf) {
        $script:ArcScriptDir
    } else {
        ''
    }
} else {
    ''
}

# --- BEGIN WINDOWS LIB SOURCES ---
if (-not [string]::IsNullOrEmpty($script:ArcScriptDir) -and (Test-Path -LiteralPath (Join-Path $script:ArcScriptDir 'lib\Address.ps1') -PathType Leaf)) {
    . (Join-Path $script:ArcScriptDir 'lib\Address.ps1')
    . (Join-Path $script:ArcScriptDir 'lib\Hardware.ps1')
    . (Join-Path $script:ArcScriptDir 'lib\Checksums.ps1')
    . (Join-Path $script:ArcScriptDir 'lib\Presets.ps1')
    . (Join-Path $script:ArcScriptDir 'lib\ConfigGen.ps1')
    . (Join-Path $script:ArcScriptDir 'lib\Tunnel.ps1')
    . (Join-Path $script:ArcScriptDir 'lib\StatusPush.ps1')
    . (Join-Path $script:ArcScriptDir 'lib\Service.ps1')
} else {
    throw 'Unable to locate Windows PowerShell libraries (windows\lib\*.ps1).'
}
# --- END WINDOWS LIB SOURCES ---

function Write-ArcInfo {
    param([string]$Message)
    Write-Host $Message -ForegroundColor White
}

function Write-ArcOk {
    param([string]$Message)
    Write-Host "[OK] $Message" -ForegroundColor Green
}

function Write-ArcWarn {
    param([string]$Message)
    [Console]::Error.WriteLine("[WARN] $Message")
}

function Write-ArcErr {
    param([string]$Message)
    [Console]::Error.WriteLine("[ERROR] $Message")
}

function Show-ArcUsage {
    @'
Arc Node Installer (Windows) - Sovereign XBT (Blake2b) Bitcoin Knots & DATUM Gateway

Usage:
  powershell -ExecutionPolicy Bypass -File install.ps1 [options]

Options (POSIX --flag and PowerShell -Flag forms are both accepted):
  --mode <local|vps>                Deployment profile (default: local)
  --address <bc1...|1...|3...>      Public XBT/Bitcoin mainnet receiving address
  --worker <name>                   Worker identifier (default: sanitized hostname)
  --hash-source <spot-hash|lan-asic|local-miner|vps>
                                    Primary Blake2b hashrate source
  --hash-tier <starter|small|medium|large>
                                    Hashrate size preset for share difficulty
  --pool-mode <pool|solo>           Default: pool (solo builds templates locally only)
  --pool-host <host>                Default: datum.arcxbt.com
  --pool-port <port>                Default: 23335
  --pool-pubkey <128-hex>           Arc Pool ratum-prime public key (128 hex chars)
  --enable-charity-split            Enable optional zero-fork 0.5% ~charity modifier (off by default)
  --charity-address <addr>          Override charity receiving address
  --dashboard-url <url>             Default: https://pool.arcxbt.com
  --tunnel <auto|none|custom>       Spot-hash NAT traversal mode
  --tunnel-endpoint <host:port>     Required when --tunnel custom
  --config-dir <path>               Default: %LOCALAPPDATA%\ArcXBT
  --prune-mb <mb>                   Override prune cap (0 = full node; min 550 if > 0)
  --allow-legacy-xbt-prefix         Test/migration flag only (accepts xbt1... mock)
  --no-telemetry                    Disable outbound paired status heartbeat (ADR-009)
  --no-browser                      Print paired dashboard URL without auto-opening browser
  --skip-download                   Write configs without downloading runtime binaries
  --no-launch                       Write configs/install binaries without starting services
  --dry-run                         Validate inputs & print planned actions (no writes)
  --non-interactive                 Fail fast on missing flags instead of prompting
  --template-preset <id>            Block-template preset (default: arc-standard)
  --template-config <path>          Custom preset JSON, required when --template-preset custom
  --print-fingerprint               Print this installer's Hash Security Fingerprint and exit
  -h, --help                        Print this help message
'@ | Write-Host
}

function Show-ArcHashFingerprint {
    Write-Host ''
    Write-ArcInfo 'Hash Security Fingerprint'
    if (-not [string]::IsNullOrEmpty($script:ArcSelfPath) -and (Test-Path -LiteralPath $script:ArcSelfPath -PathType Leaf)) {
        $sha = Get-ArcFileSha256 -Path $script:ArcSelfPath
        $fp = Format-ArcShortFingerprint -Digest $sha
        Write-Host "  Installer     : $fp"
        Write-Host "  SHA-256       : $sha"
        Write-Host '  Compare with  : SHA256SUMS / FINGERPRINT on the GitHub Release, README, or arcxbt.com'
    } else {
        Write-Host '  Installer     : unavailable (streamed in memory)'
        Write-Host '  Next step     : save install.ps1, then run: Get-FileHash .\install.ps1 -Algorithm SHA256'
        Write-Host '                  Compare the digest and fingerprint against SHA256SUMS before running.'
    }
    Write-Host "  Upstream pins : Bitcoin Knots $($script:ArcKnotsVersion) | ratum-gateway v$($script:ArcRatumVersion) (SHA-256 verified before extract)"
    Write-Host ''
}

function Get-ArcSourcePoolsPath {
    if (-not [string]::IsNullOrEmpty($script:ArcRepoRoot)) {
        $p = Join-Path $script:ArcRepoRoot 'config\pools.json'
        if (Test-Path -LiteralPath $p -PathType Leaf) { return $p }
    }
    return ''
}

function Get-ArcSourcePresetDir {
    if (-not [string]::IsNullOrEmpty($script:ArcRepoRoot)) {
        $d = Join-Path $script:ArcRepoRoot 'config\template-presets'
        if (Test-Path -LiteralPath $d -PathType Container) { return $d }
    }
    return ''
}

function Get-ArcDefaultPoolPubkey {
    $poolsPath = Get-ArcSourcePoolsPath
    if (-not [string]::IsNullOrEmpty($poolsPath)) {
        $val = Get-ArcPoolsPrimaryField -PoolsJsonPath $poolsPath -Field 'pool_pubkey'
        if (-not [string]::IsNullOrEmpty($val)) { return $val }
    }
    if (Get-Command Get-ArcEmbeddedPoolsField -ErrorAction SilentlyContinue) {
        $val = Get-ArcEmbeddedPoolsField -Field 'pool_pubkey'
        if (-not [string]::IsNullOrEmpty($val)) { return $val }
    }
    return $script:ArcPlaceholderPoolPubkey
}

function Get-ArcDefaultCharityAddress {
    $poolsPath = Get-ArcSourcePoolsPath
    if (-not [string]::IsNullOrEmpty($poolsPath)) {
        $val = Get-ArcPoolsPrimaryField -PoolsJsonPath $poolsPath -Field 'charity_address'
        if (-not [string]::IsNullOrEmpty($val)) { return $val }
    }
    if (Get-Command Get-ArcEmbeddedPoolsField -ErrorAction SilentlyContinue) {
        $val = Get-ArcEmbeddedPoolsField -Field 'charity_address'
        if (-not [string]::IsNullOrEmpty($val)) { return $val }
    }
    return ''
}

function Test-ArcSafeConfigPath {
    param([string]$PathValue)
    if ([string]::IsNullOrEmpty($PathValue)) {
        Write-ArcErr 'Invalid --config-dir: path cannot be empty.'
        return $false
    }
    if ($PathValue -match '[\x00-\x1f\x7f]') {
        Write-ArcErr 'Invalid --config-dir: control characters are not allowed.'
        return $false
    }
    $norm = $PathValue.Replace('\', '/')
    if (("/$norm/") -match '/\.\./|/\./') {
        Write-ArcErr "Invalid --config-dir: relative '.' or '..' segments are not allowed."
        return $false
    }
    return $true
}

function Test-ArcDashboardUrl {
    param([string]$Url)
    if ([string]::IsNullOrEmpty($Url) -or ($Url -notmatch '^https?://[^\s\x00-\x1f\x7f]+$')) {
        Write-ArcErr 'Invalid --dashboard-url: expected an http(s):// URL without whitespace or control characters.'
        return $false
    }
    return $true
}

function Test-ArcTunnelEndpointSyntax {
    param([string]$Endpoint)
    if ([string]::IsNullOrEmpty($Endpoint) -or (-not $Endpoint.Contains(':'))) {
        Write-ArcErr 'Invalid --tunnel-endpoint: expected <host:port>.'
        return $false
    }
    $idx = $Endpoint.LastIndexOf(':')
    $h = $Endpoint.Substring(0, $idx)
    $p = $Endpoint.Substring($idx + 1)
    if (-not (Test-ArcValidHost -HostName $h) -or -not (Test-ArcValidPort -Port $p)) {
        Write-ArcErr 'Invalid --tunnel-endpoint: host must be valid and port must be 1..65535.'
        return $false
    }
    return $true
}

function Show-ArcHardwareBanner {
    param(
        [PSCustomObject]$Platform,
        [string]$ConfigDir
    )
    $battNote = if ($Platform.HasBattery) {
        'Battery detected (laptop-friendly tuning)'
    } else {
        'AC / Desktop'
    }
    Write-Host ''
    Write-Host '=== Arc Node Installer (XBT Blake2b - Windows Native) ===' -ForegroundColor DarkYellow
    Write-Host "Sovereign pruned Bitcoin Knots $($script:ArcKnotsVersion) + ratum-gateway v$($script:ArcRatumVersion)" -ForegroundColor Gray
    Write-Host ''
    Write-ArcInfo 'Hardware Preflight'
    Write-Host "  System      : $($Platform.Distro) ($($Platform.Arch))"
    Write-Host "  CPU / RAM   : $($Platform.CpuBrand) | $($Platform.CpuCores) cores | $($Platform.RamMb) MB RAM"
    Write-Host "  Disk / Power: $($Platform.DiskFreeGb) GB free | $battNote"
    Write-Host "  Install Dir : $ConfigDir"
    Write-Host ''
}

function Show-ArcEconomicsAndCard {
    param(
        [hashtable]$State,
        [string]$PoolsJsonPath = ''
    )
    $displayHost = $State['ARC_STRATUM_LISTEN_ADDR']
    $displayPort = $State['ARC_STRATUM_LISTEN_PORT']
    if ($State['ARC_TUNNEL_MODE'] -eq 'custom' -and -not [string]::IsNullOrEmpty($State['ARC_TUNNEL_ENDPOINT'])) {
        $idx = $State['ARC_TUNNEL_ENDPOINT'].LastIndexOf(':')
        $displayHost = $State['ARC_TUNNEL_ENDPOINT'].Substring(0, $idx)
        $displayPort = $State['ARC_TUNNEL_ENDPOINT'].Substring($idx + 1)
    } elseif ($State['ARC_HASH_SOURCE'] -eq 'lan-asic') {
        $displayHost = Get-ArcLanIP
    } elseif ($State['ARC_HASH_SOURCE'] -eq 'spot-hash' -and $State['ARC_TUNNEL_MODE'] -eq 'auto') {
        if (-not [string]::IsNullOrEmpty($State['ARC_TUNNEL_ENDPOINT'])) {
            $idx = $State['ARC_TUNNEL_ENDPOINT'].LastIndexOf(':')
            $displayHost = $State['ARC_TUNNEL_ENDPOINT'].Substring(0, $idx)
            $displayPort = $State['ARC_TUNNEL_ENDPOINT'].Substring($idx + 1)
        } else {
            $displayHost = $script:ArcDefaultTunnelRelayHost
            $displayPort = '<assigned-port>'
        }
    } elseif ($State['ARC_MODE'] -eq 'vps') {
        $displayHost = '<your-vps-public-ip>'
    }

    $workerSuffix = if ($State['ARC_ENABLE_CHARITY_SPLIT'] -eq 'true') { '~charity' } else { '' }
    $displayWorker = "$($State['ARC_ADDRESS']).$($State['ARC_WORKER'])$workerSuffix"
    $feePhrase = Get-ArcDatumFeePhrase -PoolMode $State['ARC_POOL_MODE'] -PoolsJsonPath $PoolsJsonPath
    $poolHostLabel = if ($State['ARC_POOL_MODE'] -eq 'solo') { 'local-solo' } else { $State['ARC_POOL_HOST'] }
    $dashBase = $State['ARC_DASHBOARD_URL'].TrimEnd('/')

    Write-Host ''
    Write-Host '================================================================================'
    Write-Host '  ARC MINING POOL - SOVEREIGN NODE CONFIGURATION SUMMARY'
    Write-Host '================================================================================'
    Write-Host "  Node & Gateway     : Bitcoin Knots $($script:ArcKnotsVersion) (Blake2b)"
    Write-Host "                       ratum-gateway v$($script:ArcRatumVersion) (Block Template Sovereignty ON)"
    Write-Host "  Mode               : DATUM (your node builds your blocks) | Preset: $($State['ARC_TEMPLATE_PRESET_NAME'])"
    Write-Host "  Pool Mode          : $($State['ARC_POOL_MODE']) (${poolHostLabel}:$($State['ARC_POOL_PORT']) | $feePhrase)"
    Write-Host "  Payout Address     : $($State['ARC_ADDRESS']) ($($State['ARC_ADDRESS_TYPE']), zero private keys stored)"
    Write-Host '  Coinbase Maturity  : 25,920 blocks (~180.0d nominal / ~194.4d obs., from #979,919)'
    Write-Host ''
    Write-Host '  BEFORE YOU RENT (Reference Benchmarks - Cached Fallback):'
    Write-Host '    Network Baseline : ~42.32 PH/s | 3.125 - 3.133 XBT (subsidy + tx fees)'
    Write-Host '    Intrinsic Yield  : ~2,710 - 2,760 sats/TH/day (100% uptime, 0% fee)'
    Write-Host '    Max Bid Ceiling  : <= 3,252 - 3,312 sats/TH/day (+20% cap; 3% fee, 75-90% eff.)'
    Write-Host '    Pool vs Solo     : At 100 TH/s, solo E[T] ~70.5h. Pooling smooths variance.'
    Write-Host ''
    Write-Host '  --- COPY INTO MININGRIGRENTALS (Blake2b) / TIDEHASH / ASIC ---'
    Write-Host "    Stratum URL : stratum+tcp://${displayHost}:${displayPort}"
    Write-Host "    Pool Host   : $displayHost"
    Write-Host "    Port        : $displayPort"
    Write-Host "    Workername  : $displayWorker"
    Write-Host "    Password    : $($State['ARC_MRR_PASSWORD_HINT'])"
    Write-Host '  ---------------------------------------------------------------------------'
    Write-Host ''
    if ($State['ARC_POOL_MODE'] -ne 'solo') {
        Write-Host (Get-ArcFailoverSummary -PoolMode $State['ARC_POOL_MODE'] -Worker $displayWorker)
        Write-Host ''
    }
    if ($State['ARC_TELEMETRY_DISABLED'] -ne 'true' -and -not [string]::IsNullOrEmpty($State['ARC_NODE_PAIR_CODE'])) {
        Write-Host "  PAIRED 4-LIGHT NODE DASHBOARD (Code: $($State['ARC_NODE_PAIR_CODE'])):"
        Write-Host "    ${dashBase}/my-node?code=$($State['ARC_NODE_PAIR_CODE'])"
        Write-Host ''
    }
    Write-Host '  DASHBOARD LINK:'
    Write-Host "    ${dashBase}/?miner=$($State['ARC_ADDRESS'])"
    Write-Host '================================================================================'
}

function Invoke-ArcInstallMain {
    param([string[]]$RawArgs = @())

    $mode = 'local'
    $address = ''
    $worker = ''
    $hashSource = ''
    $hashTier = ''
    $poolMode = 'pool'
    $poolHost = 'datum.arcxbt.com'
    $poolPort = 23335
    $poolPubkey = ''
    $enableCharity = $false
    $charityAddress = ''
    $dashboardUrl = 'https://pool.arcxbt.com'
    $tunnelMode = ''
    $tunnelEndpoint = ''
    $configDir = ''
    $pruneOverride = ''
    $allowLegacyXbt = $false
    $noTelemetry = $false
    $noBrowser = $false
    $skipDownload = ($env:ARC_SKIP_DOWNLOAD -eq '1')
    $noLaunch = $false
    $dryRun = $false
    $nonInteractive = $false
    $templatePreset = ''
    $templateConfig = ''
    $printFingerprint = $false

    # Parse both POSIX (--flag value) and PowerShell (-Flag value) argument styles.
    $i = 0
    while ($i -lt $RawArgs.Count) {
        $arg = [string]$RawArgs[$i]
        $norm = $arg.TrimStart('-').ToLowerInvariant().Replace('_', '-')
        $nextVal = if (($i + 1) -lt $RawArgs.Count) { [string]$RawArgs[$i + 1] } else { '' }

        switch ($norm) {
            'h' { Show-ArcUsage; return 0 }
            'help' { Show-ArcUsage; return 0 }
            'print-fingerprint' { $printFingerprint = $true; $i++; continue }
            'mode' {
                if (($i + 1) -ge $RawArgs.Count) { Write-ArcErr 'Missing value for --mode'; return 1 }
                $mode = $nextVal; $i += 2; continue
            }
            'address' {
                if (($i + 1) -ge $RawArgs.Count) { Write-ArcErr 'Missing value for --address'; return 1 }
                $address = $nextVal; $i += 2; continue
            }
            'worker' {
                if (($i + 1) -ge $RawArgs.Count) { Write-ArcErr 'Missing value for --worker'; return 1 }
                $worker = $nextVal; $i += 2; continue
            }
            'hash-source' {
                if (($i + 1) -ge $RawArgs.Count) { Write-ArcErr 'Missing value for --hash-source'; return 1 }
                $hashSource = $nextVal; $i += 2; continue
            }
            'hashsource' {
                if (($i + 1) -ge $RawArgs.Count) { Write-ArcErr 'Missing value for -HashSource'; return 1 }
                $hashSource = $nextVal; $i += 2; continue
            }
            'hash-tier' {
                if (($i + 1) -ge $RawArgs.Count) { Write-ArcErr 'Missing value for --hash-tier'; return 1 }
                $hashTier = $nextVal; $i += 2; continue
            }
            'hashtier' {
                if (($i + 1) -ge $RawArgs.Count) { Write-ArcErr 'Missing value for -HashTier'; return 1 }
                $hashTier = $nextVal; $i += 2; continue
            }
            'pool-mode' {
                if (($i + 1) -ge $RawArgs.Count) { Write-ArcErr 'Missing value for --pool-mode'; return 1 }
                $poolMode = $nextVal; $i += 2; continue
            }
            'poolmode' {
                if (($i + 1) -ge $RawArgs.Count) { Write-ArcErr 'Missing value for -PoolMode'; return 1 }
                $poolMode = $nextVal; $i += 2; continue
            }
            'pool-host' {
                if (($i + 1) -ge $RawArgs.Count) { Write-ArcErr 'Missing value for --pool-host'; return 1 }
                $poolHost = $nextVal; $i += 2; continue
            }
            'poolhost' {
                if (($i + 1) -ge $RawArgs.Count) { Write-ArcErr 'Missing value for -PoolHost'; return 1 }
                $poolHost = $nextVal; $i += 2; continue
            }
            'pool-port' {
                if (($i + 1) -ge $RawArgs.Count) { Write-ArcErr 'Missing value for --pool-port'; return 1 }
                $parsedPort = 0
                if (-not [int]::TryParse($nextVal, [ref]$parsedPort) -or $parsedPort -lt 1 -or $parsedPort -gt 65535) {
                    Write-ArcErr "Invalid --pool-port: $nextVal (expected 1..65535)"; return 1
                }
                $poolPort = $parsedPort; $i += 2; continue
            }
            'poolport' {
                if (($i + 1) -ge $RawArgs.Count) { Write-ArcErr 'Missing value for -PoolPort'; return 1 }
                $parsedPort = 0
                if (-not [int]::TryParse($nextVal, [ref]$parsedPort) -or $parsedPort -lt 1 -or $parsedPort -gt 65535) {
                    Write-ArcErr "Invalid -PoolPort: $nextVal (expected 1..65535)"; return 1
                }
                $poolPort = $parsedPort; $i += 2; continue
            }
            'pool-pubkey' {
                if (($i + 1) -ge $RawArgs.Count) { Write-ArcErr 'Missing value for --pool-pubkey'; return 1 }
                $poolPubkey = $nextVal; $i += 2; continue
            }
            'poolpubkey' {
                if (($i + 1) -ge $RawArgs.Count) { Write-ArcErr 'Missing value for -PoolPubkey'; return 1 }
                $poolPubkey = $nextVal; $i += 2; continue
            }
            'enable-charity-split' { $enableCharity = $true; $i++; continue }
            'enablecharitysplit' { $enableCharity = $true; $i++; continue }
            'charity-address' {
                if (($i + 1) -ge $RawArgs.Count) { Write-ArcErr 'Missing value for --charity-address'; return 1 }
                $charityAddress = $nextVal; $i += 2; continue
            }
            'dashboard-url' {
                if (($i + 1) -ge $RawArgs.Count) { Write-ArcErr 'Missing value for --dashboard-url'; return 1 }
                $dashboardUrl = $nextVal; $i += 2; continue
            }
            'dashboardurl' {
                if (($i + 1) -ge $RawArgs.Count) { Write-ArcErr 'Missing value for -DashboardUrl'; return 1 }
                $dashboardUrl = $nextVal; $i += 2; continue
            }
            'tunnel' {
                if (($i + 1) -ge $RawArgs.Count) { Write-ArcErr 'Missing value for --tunnel'; return 1 }
                $tunnelMode = $nextVal; $i += 2; continue
            }
            'tunnel-endpoint' {
                if (($i + 1) -ge $RawArgs.Count) { Write-ArcErr 'Missing value for --tunnel-endpoint'; return 1 }
                $tunnelEndpoint = $nextVal; $i += 2; continue
            }
            'tunnelendpoint' {
                if (($i + 1) -ge $RawArgs.Count) { Write-ArcErr 'Missing value for -TunnelEndpoint'; return 1 }
                $tunnelEndpoint = $nextVal; $i += 2; continue
            }
            'config-dir' {
                if (($i + 1) -ge $RawArgs.Count) { Write-ArcErr 'Missing value for --config-dir'; return 1 }
                $configDir = $nextVal; $i += 2; continue
            }
            'configdir' {
                if (($i + 1) -ge $RawArgs.Count) { Write-ArcErr 'Missing value for -ConfigDir'; return 1 }
                $configDir = $nextVal; $i += 2; continue
            }
            'prune-mb' {
                if (($i + 1) -ge $RawArgs.Count) { Write-ArcErr 'Missing value for --prune-mb'; return 1 }
                $pruneOverride = $nextVal; $i += 2; continue
            }
            'prunemb' {
                if (($i + 1) -ge $RawArgs.Count) { Write-ArcErr 'Missing value for -PruneMb'; return 1 }
                $pruneOverride = $nextVal; $i += 2; continue
            }
            'allow-legacy-xbt-prefix' { $allowLegacyXbt = $true; $i++; continue }
            'allowlegacyxbtprefix' { $allowLegacyXbt = $true; $i++; continue }
            'no-telemetry' { $noTelemetry = $true; $i++; continue }
            'notelemetry' { $noTelemetry = $true; $i++; continue }
            'no-browser' { $noBrowser = $true; $i++; continue }
            'nobrowser' { $noBrowser = $true; $i++; continue }
            'skip-download' { $skipDownload = $true; $i++; continue }
            'skipdownload' { $skipDownload = $true; $i++; continue }
            'no-launch' { $noLaunch = $true; $i++; continue }
            'nolaunch' { $noLaunch = $true; $i++; continue }
            'dry-run' { $dryRun = $true; $i++; continue }
            'dryrun' { $dryRun = $true; $i++; continue }
            'non-interactive' { $nonInteractive = $true; $i++; continue }
            'noninteractive' { $nonInteractive = $true; $i++; continue }
            'template-preset' {
                if (($i + 1) -ge $RawArgs.Count) { Write-ArcErr 'Missing value for --template-preset'; return 1 }
                $templatePreset = $nextVal; $i += 2; continue
            }
            'templatepreset' {
                if (($i + 1) -ge $RawArgs.Count) { Write-ArcErr 'Missing value for -TemplatePreset'; return 1 }
                $templatePreset = $nextVal; $i += 2; continue
            }
            'template-config' {
                if (($i + 1) -ge $RawArgs.Count) { Write-ArcErr 'Missing value for --template-config'; return 1 }
                $templateConfig = $nextVal; $i += 2; continue
            }
            'templateconfig' {
                if (($i + 1) -ge $RawArgs.Count) { Write-ArcErr 'Missing value for -TemplateConfig'; return 1 }
                $templateConfig = $nextVal; $i += 2; continue
            }
            default {
                Write-ArcErr "Unknown option: $arg"
                Show-ArcUsage
                return 1
            }
        }
    }

    if ($printFingerprint) {
        Show-ArcHashFingerprint
        return 0
    }

    if ($mode -ne 'local' -and $mode -ne 'vps') {
        Write-ArcErr "Invalid --mode: $mode (expected local or vps)"
        return 1
    }
    if ($poolMode -ne 'pool' -and $poolMode -ne 'solo') {
        Write-ArcErr "Invalid --pool-mode: $poolMode (expected pool or solo)"
        return 1
    }
    if ($poolMode -eq 'pool' -and (-not (Test-ArcValidHost -HostName $poolHost))) {
        Write-ArcErr "Invalid --pool-host: $poolHost"
        return 1
    }
    if (-not (Test-ArcDashboardUrl -Url $dashboardUrl)) {
        return 1
    }

    if ([string]::IsNullOrEmpty($configDir)) {
        $configDir = Get-ArcDefaultConfigDir
    }
    if (-not (Test-ArcSafeConfigPath -PathValue $configDir)) {
        return 1
    }

    $binDir = Join-Path $configDir 'bin'
    $gatewayCfgDir = Join-Path $configDir 'config'
    $knotsDir = Join-Path $configDir 'knots'
    $logsDir = Join-Path $configDir 'logs'
    $submitBlocksDir = Join-Path $logsDir 'submitted_blocks'

    $platform = Get-ArcPlatformInfo -TargetPath $configDir
    Show-ArcHardwareBanner -Platform $platform -ConfigDir $configDir
    Show-ArcHashFingerprint

    if ($platform.Os -ne 'windows' -and $env:ARC_TEST_OS -ne 'windows') {
        Write-ArcWarn "Running Windows installer on $($platform.Os) (test/simulation mode)."
    }

    $isInteractive = (-not $nonInteractive) -and ([Environment]::UserInteractive) -and (-not [Console]::IsInputRedirected)

    # Interactive 5-step wizard when flags are omitted.
    if ($isInteractive) {
        if ([string]::IsNullOrEmpty($address)) {
            Write-ArcInfo 'Step 1 of 5 - Public XBT Payout Address'
            Write-Host '  Zero-key guarantee: paste ONLY your public XBT receiving address (bc1q..., bc1p..., 1..., or 3...).'
            Write-Host '  Never enter seed phrases, WIF keys, or xprv strings.'
            while ($true) {
                $address = (Read-Host '  XBT Address').Trim()
                $chk = Test-ArcAddress -Address $address -AllowLegacyXbtPrefix:$allowLegacyXbt
                if ($chk.Valid) { break }
            }
            Write-Host ''
        }

        if ([string]::IsNullOrEmpty($worker)) {
            $defaultWorker = Format-ArcWorkerName -RawName ([System.Net.Dns]::GetHostName())
            Write-ArcInfo 'Step 2 of 5 - Worker Name'
            $inWorker = (Read-Host "  Worker name [$defaultWorker]").Trim()
            $worker = if ([string]::IsNullOrEmpty($inWorker)) { $defaultWorker } else { Format-ArcWorkerName -RawName $inWorker }
            Write-Host ''
        }

        if ([string]::IsNullOrEmpty($hashSource)) {
            Write-ArcInfo 'Step 3 of 5 - Primary Blake2b Hashrate Source'
            Write-Host '  1) Rented spot hash (MiningRigRentals Blake2b / TideHash / RouteHash) [default]'
            Write-Host '  2) LAN Blake2b ASIC on this home network'
            Write-Host '  3) Local test miner on this PC'
            Write-Host '  4) Dedicated Cloud Node / VPS'
            $choice = (Read-Host '  Select [1-4, default 1]').Trim()
            switch ($choice) {
                '2' { $hashSource = 'lan-asic' }
                '3' { $hashSource = 'local-miner' }
                '4' { $hashSource = 'vps' }
                default { $hashSource = 'spot-hash' }
            }
            Write-Host ''
        }

        if ([string]::IsNullOrEmpty($hashTier)) {
            Write-ArcInfo 'Step 4 of 5 - Expected Hashrate Size (Share Difficulty Preset)'
            Write-Host '  1) Starter / Testing (< 10 TH/s)'
            Write-Host '  2) Small Rental (10 - 150 TH/s) [default]'
            Write-Host '  3) Medium Fleet (150 - 500 TH/s)'
            Write-Host '  4) Large Fleet (500+ TH/s)'
            $tierChoice = (Read-Host '  Select [1-4, default 2]').Trim()
            switch ($tierChoice) {
                '1' { $hashTier = 'starter' }
                '3' { $hashTier = 'medium' }
                '4' { $hashTier = 'large' }
                default { $hashTier = 'small' }
            }
            Write-Host ''
        }

        if ([string]::IsNullOrEmpty($templatePreset)) {
            Write-ArcInfo 'Step 5 of 5 - Block Template Preset'
            Write-Host '  1) Arc Standard   - Recommended balanced policy [default]'
            Write-Host '  2) Core Default   - Standard Bitcoin Core mempool policy'
            Write-Host '  3) Knots Filtered - Strict spam/data-carrier filtering'
            Write-Host '  4) Max Fees       - Permissive relay prioritizing fee revenue'
            $pChoice = (Read-Host '  Select [1-4, default 1]').Trim()
            switch ($pChoice) {
                '2' { $templatePreset = 'core-default' }
                '3' { $templatePreset = 'knots-filtered' }
                '4' { $templatePreset = 'max-fees' }
                default { $templatePreset = 'arc-standard' }
            }
            Write-Host ''
        }
    }

    if ([string]::IsNullOrEmpty($address)) {
        Write-ArcErr 'Missing required --address <bc1...|1...|3...> (or run interactively).'
        return 1
    }

    $addrCheck = Test-ArcAddress -Address $address -AllowLegacyXbtPrefix:$allowLegacyXbt
    if (-not $addrCheck.Valid) {
        return 1
    }
    $address = $addrCheck.Address
    $addressType = $addrCheck.Type

    if ([string]::IsNullOrEmpty($worker)) {
        $worker = Format-ArcWorkerName -RawName ([System.Net.Dns]::GetHostName())
    } else {
        $worker = Format-ArcWorkerName -RawName $worker
    }
    if ([string]::IsNullOrEmpty($hashSource)) {
        $hashSource = if ($mode -eq 'vps') { 'vps' } else { 'spot-hash' }
    }
    if ($hashSource -notin @('spot-hash', 'lan-asic', 'local-miner', 'vps')) {
        Write-ArcErr "Invalid --hash-source: $hashSource (expected spot-hash, lan-asic, local-miner, or vps)"
        return 1
    }
    if ([string]::IsNullOrEmpty($hashTier)) {
        $hashTier = 'small'
    }
    if ($hashTier -notin @('starter', 'small', 'medium', 'large')) {
        Write-ArcErr "Invalid --hash-tier: $hashTier (expected starter, small, medium, or large)"
        return 1
    }
    if ([string]::IsNullOrEmpty($templatePreset)) {
        $templatePreset = 'arc-standard'
    }

    if ([string]::IsNullOrEmpty($tunnelMode)) {
        if ($hashSource -eq 'spot-hash' -and $mode -eq 'local') {
            $tunnelMode = 'auto'
        } else {
            $tunnelMode = 'none'
        }
    }
    if ($tunnelMode -notin @('auto', 'none', 'custom')) {
        Write-ArcErr "Invalid --tunnel: $tunnelMode (expected auto, none, or custom)"
        return 1
    }
    if ($tunnelMode -eq 'custom') {
        if ([string]::IsNullOrEmpty($tunnelEndpoint)) {
            Write-ArcErr '--tunnel custom requires --tunnel-endpoint <host:port>.'
            return 1
        }
        if (-not (Test-ArcTunnelEndpointSyntax -Endpoint $tunnelEndpoint)) {
            return 1
        }
    }

    $hwProfile = Select-ArcHardwareProfile -Platform $platform -Mode $mode -PruneOverride $pruneOverride
    if ($null -eq $hwProfile) {
        return 1
    }
    if (-not (Test-ArcPreflight -Platform $platform -Profile $hwProfile -ConfigDir $configDir)) {
        return 1
    }

    $vardiff = Get-ArcVardiffForTier -Tier $hashTier -HashSource $hashSource
    $stratumListenAddr = if ($hashSource -in @('lan-asic', 'vps') -or $mode -eq 'vps') { '0.0.0.0' } else { '127.0.0.1' }
    $stratumListenPort = 23334

    if ($poolMode -eq 'pool' -and [string]::IsNullOrEmpty($poolPubkey)) {
        $poolPubkey = Get-ArcDefaultPoolPubkey
    }
    if (-not (Test-ArcPoolPubkey -PoolMode $poolMode -Pubkey $poolPubkey -DryRun:$dryRun)) {
        return 1
    }

    if ($enableCharity) {
        if ([string]::IsNullOrEmpty($charityAddress)) {
            $charityAddress = Get-ArcDefaultCharityAddress
        }
        $chCheck = Test-ArcAddress -Address $charityAddress -AllowLegacyXbtPrefix:$allowLegacyXbt
        if (-not $chCheck.Valid) {
            Write-ArcErr 'Invalid --charity-address: must be a valid mainnet XBT/Bitcoin address.'
            return 1
        }
        $charityAddress = $chCheck.Address
    }

    # Resolve block template preset.
    $srcPresetDir = Get-ArcSourcePresetDir
    $tempPresetDir = ''
    if ([string]::IsNullOrEmpty($srcPresetDir) -and (Get-Command Write-ArcEmbeddedPreset -ErrorAction SilentlyContinue)) {
        $tempPresetDir = Join-Path ([System.IO.Path]::GetTempPath()) ("arc-presets-" + [Guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $tempPresetDir -Force | Out-Null
        Write-ArcEmbeddedPreset -DestDir $tempPresetDir | Out-Null
        $srcPresetDir = $tempPresetDir
    }
    $resolvedPreset = Resolve-ArcPreset -PresetId $templatePreset -CustomPath $templateConfig -PresetDir $srcPresetDir
    if ($null -eq $resolvedPreset) {
        if (-not [string]::IsNullOrEmpty($tempPresetDir) -and (Test-Path -LiteralPath $tempPresetDir)) {
            Remove-Item -LiteralPath $tempPresetDir -Recurse -Force -ErrorAction SilentlyContinue
        }
        return 1
    }

    $knotsAsset = Get-ArcKnotsAsset -Os 'windows' -Arch 'x86_64'
    $ratumAsset = Get-ArcRatumAsset -Os 'windows' -Arch 'x86_64'
    if ($null -eq $knotsAsset -or $null -eq $ratumAsset) {
        return 1
    }

    $pairCode = ''
    $statusToken = ''
    if (-not $noTelemetry) {
        $existingStatePath = Join-Path $gatewayCfgDir 'state.env'
        $existingState = Read-ArcStateEnv -Path $existingStatePath
        if ($existingState.ContainsKey('ARC_NODE_PAIR_CODE') -and $existingState['ARC_NODE_PAIR_CODE'] -match '^ARC-[A-Z0-9]{4}$') {
            $pairCode = $existingState['ARC_NODE_PAIR_CODE']
        } else {
            $pairCode = New-ArcPairCode
        }
        if ($existingState.ContainsKey('ARC_NODE_STATUS_TOKEN') -and $existingState['ARC_NODE_STATUS_TOKEN'] -match '^[0-9a-f]{48}$') {
            $statusToken = $existingState['ARC_NODE_STATUS_TOKEN']
        } else {
            $statusToken = New-ArcStatusToken
        }
    }

    $state = @{
        ARC_MODE                 = $mode
        ARC_ADDRESS              = $address
        ARC_ADDRESS_TYPE         = $addressType
        ARC_WORKER               = $worker
        ARC_HASH_SOURCE          = $hashSource
        ARC_HASH_TIER            = $hashTier
        ARC_POOL_MODE            = $poolMode
        ARC_POOL_HOST            = $poolHost
        ARC_POOL_PORT            = [string]$poolPort
        ARC_POOL_PUBKEY          = $poolPubkey
        ARC_POOL_URL             = $dashboardUrl
        ARC_DASHBOARD_URL        = $dashboardUrl
        ARC_ENABLE_CHARITY_SPLIT = if ($enableCharity) { 'true' } else { 'false' }
        ARC_CHARITY_ADDRESS      = $charityAddress
        ARC_TUNNEL_MODE          = $tunnelMode
        ARC_TUNNEL_ENDPOINT      = $tunnelEndpoint
        ARC_STRATUM_LISTEN_ADDR  = $stratumListenAddr
        ARC_STRATUM_LISTEN_PORT  = [string]$stratumListenPort
        ARC_VARDIFF_MIN          = [string]$vardiff.VardiffMin
        ARC_MRR_PASSWORD_HINT    = $vardiff.MrrPasswordHint
        ARC_PROFILE_NAME         = $hwProfile.ProfileName
        ARC_PRUNE_MB             = [string]$hwProfile.PruneMb
        ARC_DBCACHE_MB           = [string]$hwProfile.DbcacheMb
        ARC_PAR                  = [string]$hwProfile.Par
        ARC_MAXMEMPOOL_MB        = [string]$hwProfile.MaxMempoolMb
        ARC_MAXCONNECTIONS       = [string]$hwProfile.MaxConnections
        ARC_TXINDEX              = [string]$hwProfile.TxIndex
        ARC_TEMPLATE_PRESET_ID   = $resolvedPreset.Id
        ARC_TEMPLATE_PRESET_NAME = $resolvedPreset.Name
        ARC_NODE_PAIR_CODE       = $pairCode
        ARC_NODE_STATUS_TOKEN    = $statusToken
        ARC_TELEMETRY_DISABLED   = if ($noTelemetry) { 'true' } else { 'false' }
        ARC_KNOTS_VERSION        = $script:ArcKnotsVersion
        ARC_RATUM_VERSION        = $script:ArcRatumVersion
        ARC_CONFIG_DIR           = $configDir
    }

    $srcPoolsPath = Get-ArcSourcePoolsPath

    if ($dryRun) {
        Write-ArcInfo 'Dry-Run Plan (no files will be written, no services started)'
        Write-Host "  Hardware Profile   : $($hwProfile.ProfileName) (prune=$($hwProfile.PruneMb) MB, dbcache=$($hwProfile.DbcacheMb) MB, par=$($hwProfile.Par), txindex=$($hwProfile.TxIndex))"
        Write-Host "  Template Preset    : $($resolvedPreset.Name) ($($resolvedPreset.Id))"
        Write-Host "  Charity Split      : $($state['ARC_ENABLE_CHARITY_SPLIT'])"
        Write-Host "  Reachability       : tunnel=$tunnelMode | stratum=${stratumListenAddr}:${stratumListenPort}"
        $telLabel = if ($noTelemetry) { 'disabled (--no-telemetry)' } else { "enabled (code=$pairCode)" }
        Write-Host "  Paired Telemetry   : $telLabel"
        Write-Host '  Loopback APIs      : RPC 127.0.0.1:8332 | Admin 127.0.0.1:7152 | Miner 127.0.0.1:8000'
        Write-Host ''
        Write-ArcInfo 'Pinned Verified Binaries (windows/x86_64)'
        Write-Host "  Bitcoin Knots      : $($knotsAsset.Filename)"
        Write-Host "    SHA-256          : $($knotsAsset.Sha256)"
        Write-Host "    fingerprint      : $(Format-ArcShortFingerprint -Digest $knotsAsset.Sha256)"
        Write-Host "  ratum-gateway      : $($ratumAsset.Filename)"
        Write-Host "    SHA-256          : $($ratumAsset.Sha256)"
        Write-Host "    fingerprint      : $(Format-ArcShortFingerprint -Digest $ratumAsset.Sha256)"
        Write-Host ''
        Write-ArcInfo 'Planned Config Outputs (per-user NTFS ACLs)'
        Write-Host "  $(Join-Path $knotsDir 'bitcoin.conf')"
        Write-Host "  $(Join-Path $gatewayCfgDir 'datum_gateway_config.json')"
        Write-Host "  $(Join-Path $gatewayCfgDir 'state.env')"
        Show-ArcEconomicsAndCard -State $state -PoolsJsonPath $srcPoolsPath
        Write-ArcOk 'Dry run completed cleanly with zero filesystem mutations.'
        if (-not [string]::IsNullOrEmpty($tempPresetDir) -and (Test-Path -LiteralPath $tempPresetDir)) {
            Remove-Item -LiteralPath $tempPresetDir -Recurse -Force -ErrorAction SilentlyContinue
        }
        return 0
    }

    # Create private per-user directories.
    foreach ($dir in @($configDir, $gatewayCfgDir, $knotsDir, $logsDir, $submitBlocksDir, $binDir)) {
        New-ArcPrivateDirectory -Path $dir
    }

    # Install pools.json into config\pools.json.
    $destPoolsPath = Join-Path $gatewayCfgDir 'pools.json'
    if (-not [string]::IsNullOrEmpty($srcPoolsPath) -and (Test-Path -LiteralPath $srcPoolsPath -PathType Leaf)) {
        Write-ArcPrivateUtf8File -Path $destPoolsPath -Content ([System.IO.File]::ReadAllText($srcPoolsPath))
    } elseif (Get-Command Write-ArcEmbeddedPoolsJson -ErrorAction SilentlyContinue) {
        Write-ArcEmbeddedPoolsJson -DestPath $destPoolsPath | Out-Null
    }

    # Install template presets into config\template-presets\.
    $destPresetDir = Join-Path $gatewayCfgDir 'template-presets'
    New-ArcPrivateDirectory -Path $destPresetDir
    if (-not [string]::IsNullOrEmpty($srcPresetDir) -and (Test-Path -LiteralPath $srcPresetDir -PathType Container)) {
        foreach ($pf in (Get-ChildItem -LiteralPath $srcPresetDir -Filter '*.json' -File)) {
            Write-ArcPrivateUtf8File -Path (Join-Path $destPresetDir $pf.Name) -Content ([System.IO.File]::ReadAllText($pf.FullName))
        }
    }
    if (-not [string]::IsNullOrEmpty($tempPresetDir) -and (Test-Path -LiteralPath $tempPresetDir)) {
        Remove-Item -LiteralPath $tempPresetDir -Recurse -Force -ErrorAction SilentlyContinue
    }

    $activePresetFile = $resolvedPreset.File
    if ($templatePreset -eq 'custom') {
        $customDest = Join-Path $destPresetDir 'custom.json'
        Write-ArcPrivateUtf8File -Path $customDest -Content ([System.IO.File]::ReadAllText($templateConfig))
        $activePresetFile = $customDest
    } else {
        $activePresetFile = Join-Path $destPresetDir "$($resolvedPreset.Id).json"
    }

    # Configure tunnel state.
    if (-not (Set-ArcTunnelConfig -TunnelMode $tunnelMode -TunnelEndpoint $tunnelEndpoint -ConfigDir $configDir -BinDir $binDir -StratumPort $stratumListenPort)) {
        return 1
    }

    # Write bitcoin.conf, datum_gateway_config.json, state.env (UTF-8 without BOM, private ACLs).
    $bitcoinConfPath = Join-Path $knotsDir 'bitcoin.conf'
    $okConf = Write-ArcBitcoinConf `
        -OutputPath $bitcoinConfPath `
        -PruneMb $hwProfile.PruneMb `
        -DbcacheMb $hwProfile.DbcacheMb `
        -Par $hwProfile.Par `
        -MaxMempoolMb $hwProfile.MaxMempoolMb `
        -MaxConnections $hwProfile.MaxConnections `
        -TxIndex $hwProfile.TxIndex `
        -Mode $mode `
        -KnotsVersion $script:ArcKnotsVersion `
        -TemplatePresetFile $activePresetFile `
        -TemplatePresetId $resolvedPreset.Id `
        -TemplatePresetName $resolvedPreset.Name
    if (-not $okConf) { return 1 }

    $gwJsonPath = Join-Path $gatewayCfgDir 'datum_gateway_config.json'
    $preserveAdmin = ''
    if (Test-Path -LiteralPath $gwJsonPath -PathType Leaf) {
        try {
            $oldRaw = [System.IO.File]::ReadAllText($gwJsonPath)
            if ($oldRaw -match '"admin_password"\s*:\s*"([0-9a-fA-F]{48})"') {
                $preserveAdmin = $Matches[1]
            }
        } catch {
            $null = $_
        }
    }

    $okGw = Write-ArcGatewayConfig `
        -OutputPath $gwJsonPath `
        -PoolAddress $address `
        -CookieFile (Join-Path $knotsDir '.cookie') `
        -SubmitBlocksDir $submitBlocksDir `
        -LogFile (Join-Path $logsDir 'ratum-gateway.log') `
        -StratumListenAddr $stratumListenAddr `
        -StratumListenPort $stratumListenPort `
        -VardiffMin $vardiff.VardiffMin `
        -PoolMode $poolMode `
        -PoolHost $poolHost `
        -PoolPort $poolPort `
        -PoolPubkey $poolPubkey `
        -PoolUrl $dashboardUrl `
        -WorkerName $worker `
        -EnableCharitySplit $enableCharity `
        -CharityAddress $charityAddress `
        -PreserveAdminHex $preserveAdmin `
        -DryRun:$dryRun
    if (-not $okGw) { return 1 }

    $stateEnvPath = Join-Path $gatewayCfgDir 'state.env'
    Write-ArcStateEnv -OutputPath $stateEnvPath -State $state
    Write-ArcOk "Wrote user-private configuration files under $configDir"

    # Download and SHA-256 verify pinned win64 binaries.
    if ($skipDownload) {
        Write-ArcWarn 'Skipping binary downloads (--skip-download / ARC_SKIP_DOWNLOAD=1).'
    } else {
        Write-ArcInfo "Downloading and verifying Bitcoin Knots $($script:ArcKnotsVersion) (windows/x86_64)..."
        if (-not (Invoke-ArcDownloadAndVerify -Url $knotsAsset.Url -Filename $knotsAsset.Filename -ExpectedSha256 $knotsAsset.Sha256 -DestDir $binDir -WantedBinaries @('bitcoind.exe', 'bitcoin-cli.exe'))) {
            return 1
        }
        Write-ArcOk "Installed verified bitcoind.exe & bitcoin-cli.exe in $binDir"

        Write-ArcInfo "Downloading and verifying ratum-gateway v$($script:ArcRatumVersion) (windows/x86_64)..."
        if (-not (Invoke-ArcDownloadAndVerify -Url $ratumAsset.Url -Filename $ratumAsset.Filename -ExpectedSha256 $ratumAsset.Sha256 -DestDir $binDir -WantedBinaries @('ratum-gateway.exe'))) {
            return 1
        }
        Write-ArcOk "Installed verified ratum-gateway.exe in $binDir"
    }

    # Install arc-node CLI (arc-node.ps1 + arc-node.cmd) and PowerShell libraries into %LOCALAPPDATA%\ArcXBT\lib.
    $libInstallDir = Join-Path $configDir 'lib'
    New-ArcPrivateDirectory -Path $libInstallDir
    $srcCliPs1 = if (-not [string]::IsNullOrEmpty($script:ArcScriptDir)) { Join-Path $script:ArcScriptDir 'bin\arc-node.ps1' } else { '' }
    $srcCliCmd = if (-not [string]::IsNullOrEmpty($script:ArcScriptDir)) { Join-Path $script:ArcScriptDir 'bin\arc-node.cmd' } else { '' }
    if (-not [string]::IsNullOrEmpty($srcCliPs1) -and (Test-Path -LiteralPath $srcCliPs1 -PathType Leaf)) {
        Write-ArcPrivateUtf8File -Path (Join-Path $binDir 'arc-node.ps1') -Content ([System.IO.File]::ReadAllText($srcCliPs1))
        if (Test-Path -LiteralPath $srcCliCmd -PathType Leaf) {
            Write-ArcPrivateUtf8File -Path (Join-Path $binDir 'arc-node.cmd') -Content ([System.IO.File]::ReadAllText($srcCliCmd))
        }
        $srcLibDir = Join-Path $script:ArcScriptDir 'lib'
        foreach ($lf in (Get-ChildItem -LiteralPath $srcLibDir -Filter '*.ps1' -File)) {
            Write-ArcPrivateUtf8File -Path (Join-Path $libInstallDir $lf.Name) -Content ([System.IO.File]::ReadAllText($lf.FullName))
        }
        Write-ArcOk "Installed arc-node CLI in $(Join-Path $binDir 'arc-node.cmd')"
    } elseif (Get-Command Install-ArcEmbeddedCli -ErrorAction SilentlyContinue) {
        Install-ArcEmbeddedCli -BinDir $binDir -LibDir $libInstallDir | Out-Null
        Write-ArcOk "Installed arc-node CLI in $(Join-Path $binDir 'arc-node.cmd')"
    }

    Show-ArcEconomicsAndCard -State $state -PoolsJsonPath $destPoolsPath

    if ($noLaunch) {
        Write-ArcOk 'Installation complete (--no-launch set; services not started).'
        Write-Host ''
        Write-Host 'Manual launch commands:'
        Write-Host "  `"$(Join-Path $binDir 'bitcoind.exe')`" -conf=`"$bitcoinConfPath`" -datadir=`"$knotsDir`""
        Write-Host "  `"$(Join-Path $binDir 'ratum-gateway.exe')`" -c `"$gwJsonPath`""
        Write-Host ''
    } else {
        $enableTunnelSvc = ($tunnelMode -eq 'auto') -and (Test-Path -LiteralPath (Join-Path $binDir 'arc-tunnel.exe') -PathType Leaf)
        if (-not (Install-ArcService -Mode $mode -ConfigDir $configDir -EnableTunnel $enableTunnelSvc -TelemetryDisabled $noTelemetry)) {
            return 1
        }
        if ($env:ARC_SKIP_SHELL_PATH -ne '1') {
            $null = Add-ArcUserPath -BinDir $binDir
        }
        $null = Set-ArcFirewallRule -HashSource $hashSource -StratumPort $stratumListenPort
        Write-ArcOk 'Per-user scheduled tasks installed and started.'

        $stratumOk = $false
        if ($env:ARC_SERVICE_NO_ACTIVATE -ne '1') {
            $stratumOk = Test-ArcStratumLocal -HostName '127.0.0.1' -Port $stratumListenPort -TimeoutSec 2
            if ($tunnelMode -eq 'custom' -and -not [string]::IsNullOrEmpty($tunnelEndpoint)) {
                $idx = $tunnelEndpoint.LastIndexOf(':')
                $extH = $tunnelEndpoint.Substring(0, $idx)
                $extP = [int]$tunnelEndpoint.Substring($idx + 1)
                if (-not (Test-ArcTcpExternal -HostName $extH -Port $extP -TimeoutSec 4)) {
                    Write-ArcWarn "External TCP probe to $tunnelEndpoint did not succeed yet; verify port forwarding before renting spot hash."
                }
            }
        }

        if ((-not $noTelemetry) -and (-not [string]::IsNullOrEmpty($pairCode))) {
            $null = Send-ArcNodeStatus `
                -DashboardUrl $dashboardUrl `
                -PairCode $pairCode `
                -StatusToken $statusToken `
                -MinerAddress $address `
                -WorkerName $worker `
                -PoolMode $poolMode `
                -HashSource $hashSource `
                -StratumListenPort $stratumListenPort `
                -TunnelMode $tunnelMode `
                -TunnelEndpoint $tunnelEndpoint `
                -NodeRunning $true `
                -GatewayRunning $true `
                -StratumReady $stratumOk
            Write-Host ''
            Write-Host 'Paired 4-Light Node Dashboard:'
            $null = Open-ArcDashboardUrl `
                -PairCode $pairCode `
                -DashboardUrl $dashboardUrl `
                -DryRun:$dryRun `
                -NoBrowser:$noBrowser `
                -NonInteractive:$nonInteractive `
                -Interactive:$isInteractive
        }

        Write-Host ''
        Write-Host 'Day-2 management commands (open a new PowerShell or CMD window):'
        Write-Host '  arc-node status'
        Write-Host '  arc-node status --json'
        Write-Host '  arc-node link --open'
        Write-Host '  arc-node watch'
        Write-Host '  arc-node verify --mode live'
        Write-Host '  arc-node rental-card'
        Write-Host '  arc-node logs gateway'
        Write-Host ''
    }

    return 0
}

if ($MyInvocation.InvocationName -ne '.') {
    $exitCode = Invoke-ArcInstallMain -RawArgs $args
    exit $exitCode
}
