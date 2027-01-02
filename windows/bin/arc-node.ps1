# windows/bin/arc-node.ps1 - Sovereign XBT (Blake2b) node & DATUM gateway management CLI
# for Windows 10/11 (x86_64).
# Repository: https://github.com/buildquietly11/arc-node-installer
# Compatible with stock Windows PowerShell 5.1+ and PowerShell 7+.

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:ArcCliScriptPath = if (-not [string]::IsNullOrEmpty($PSCommandPath)) { $PSCommandPath } else { $MyInvocation.MyCommand.Path }
$script:ArcCliScriptDir = if (-not [string]::IsNullOrEmpty($script:ArcCliScriptPath)) { Split-Path -Path $script:ArcCliScriptPath -Parent } else { '' }

function Write-ArcCliInfo {
    param([string]$Message)
    Write-Host $Message -ForegroundColor White
}

function Write-ArcCliOk {
    param([string]$Message)
    Write-Host "[OK] $Message" -ForegroundColor Green
}

function Write-ArcCliWarn {
    param([string]$Message)
    [Console]::Error.WriteLine("[WARN] $Message")
}

function Write-ArcCliErr {
    param([string]$Message)
    [Console]::Error.WriteLine("[ERROR] $Message")
}

function Resolve-ArcCliLibDir {
    param([string]$ConfigDir = '')
    $candidates = @()
    if (-not [string]::IsNullOrEmpty($script:ArcCliScriptDir)) {
        $parent = Split-Path -Path $script:ArcCliScriptDir -Parent
        if ($parent) {
            $candidates += (Join-Path $parent 'lib')
        }
    }
    if (-not [string]::IsNullOrEmpty($ConfigDir)) {
        $candidates += (Join-Path $ConfigDir 'lib')
    }
    if (-not [string]::IsNullOrEmpty($env:ARC_CONFIG_DIR)) {
        $candidates += (Join-Path $env:ARC_CONFIG_DIR 'lib')
    }
    if (-not [string]::IsNullOrEmpty($env:LOCALAPPDATA)) {
        $candidates += (Join-Path $env:LOCALAPPDATA 'ArcXBT\lib')
    }
    foreach ($c in $candidates) {
        if (-not [string]::IsNullOrEmpty($c) -and
            (Test-Path -LiteralPath (Join-Path $c 'Service.ps1') -PathType Leaf) -and
            (Test-Path -LiteralPath (Join-Path $c 'ConfigGen.ps1') -PathType Leaf)) {
            return $c
        }
    }
    return ''
}

function Import-ArcCliLib {
    param([string]$ConfigDir = '')
    $libDir = Resolve-ArcCliLibDir -ConfigDir $ConfigDir
    if ([string]::IsNullOrEmpty($libDir)) {
        Write-ArcCliErr 'Unable to locate arc-node PowerShell libraries (lib\*.ps1).'
        return $false
    }
    foreach ($name in @('Address.ps1', 'Hardware.ps1', 'Checksums.ps1', 'Presets.ps1', 'ConfigGen.ps1', 'Tunnel.ps1', 'StatusPush.ps1', 'Service.ps1')) {
        $fp = Join-Path $libDir $name
        if (Test-Path -LiteralPath $fp -PathType Leaf) {
            . $fp
        }
    }
    return $true
}

function Show-ArcCliUsage {
    @'
arc-node (Windows) - Sovereign XBT (Blake2b) Node & DATUM Gateway CLI

Usage:
  arc-node [--config-dir <path>] <command> [options]

Commands:
  status [--json]                     Show node, gateway, sync, and pairing status (ADR-010 JSON)
  link [--open]                       Show (or open) the paired 4-Light Node Dashboard URL
  rental-card                         Print ready-to-paste MRR / TideHash / RouteHash order card
  verify [--mode live|mock] [--verbose]
                                      Run 6-stage Pre-Spend Flight Check
  watch [--once] [--interval <sec>]   Push paired 4-light heartbeat (ADR-009)
  preset list|show <id>|set <id> [--config <path>]
                                      Inspect or switch Knots block-template policy preset
  switch-pool <arc|convoy|solo|custom> [--host <h>] [--port <p>] [--pubkey <hex>] [--url <u>] [--dry-run]
                                      Switch DATUM upstream pool or solo mode
  set-tunnel [<host:port>|--ngrok|--clear]
                                      Configure or clear spot-hash Stratum reachability endpoint
  logs [knots|gateway|tunnel|all] [--lines <n>] [--follow]
                                      Inspect local node/gateway logs
  start|stop|restart [knots|gateway|tunnel|all]
                                      Control per-user Windows Task Scheduler services
  update [--check]                    Check or atomically update pinned win64 binaries
  uninstall [--purge-data] [--yes]    Remove tasks, binaries, and configs (preserves chainstate by default)
'@ | Write-Host
}

function Test-ArcSafeConfigDir {
    param([string]$RawPath)
    if ([string]::IsNullOrEmpty($RawPath)) {
        Write-ArcCliErr 'Refusing empty --config-dir.'
        return $false
    }
    if ($RawPath -match '[\x00-\x1f\x7f]') {
        Write-ArcCliErr 'Invalid --config-dir: control characters are not allowed.'
        return $false
    }
    $normForward = $RawPath.Replace('\', '/')
    if (("/$normForward/") -match '/\.\./|/\./') {
        Write-ArcCliErr "Invalid --config-dir: relative '.' or '..' segments are not allowed."
        return $false
    }
    $trimmed = $RawPath.TrimEnd('\', '/')
    if ([string]::IsNullOrEmpty($trimmed) -or $trimmed -match '^[A-Za-z]:$') {
        Write-ArcCliErr "Refusing unsafe root directory for --config-dir: $RawPath"
        return $false
    }

    $blocked = @(
        '/', '/etc', '/usr', '/var', '/tmp', '/home', '/root', '/opt',
        'C:\Windows', 'C:\Program Files', 'C:\Program Files (x86)', 'C:\Users', 'C:\ProgramData'
    )
    if (-not [string]::IsNullOrEmpty($env:USERPROFILE)) { $blocked += $env:USERPROFILE.TrimEnd('\', '/') }
    if (-not [string]::IsNullOrEmpty($env:LOCALAPPDATA)) { $blocked += $env:LOCALAPPDATA.TrimEnd('\', '/') }
    if (-not [string]::IsNullOrEmpty($env:APPDATA)) { $blocked += $env:APPDATA.TrimEnd('\', '/') }
    if (-not [string]::IsNullOrEmpty($env:HOME)) { $blocked += $env:HOME.TrimEnd('\', '/') }

    foreach ($b in $blocked) {
        if ($trimmed.Equals($b, [System.StringComparison]::OrdinalIgnoreCase)) {
            Write-ArcCliErr "Refusing unsafe system or home path for --config-dir: $RawPath"
            return $false
        }
    }
    return $true
}

function Get-ArcCliPath {
    param([string]$OverrideConfigDir = '')
    $cfgDir = $OverrideConfigDir
    if ([string]::IsNullOrEmpty($cfgDir)) { $cfgDir = $env:ARC_CONFIG_DIR }
    if ([string]::IsNullOrEmpty($cfgDir)) { $cfgDir = Get-ArcDefaultConfigDir }
    if (-not (Test-ArcSafeConfigDir -RawPath $cfgDir)) { return $null }
    $cfgDir = $cfgDir.TrimEnd('\', '/')

    $cfgSub = Join-Path $cfgDir 'config'
    $knotsDir = Join-Path $cfgDir 'knots'
    $logsDir = Join-Path $cfgDir 'logs'
    $binDir = Join-Path $cfgDir 'bin'

    return [PSCustomObject]@{
        RootDir         = $cfgDir
        BinDir          = $binDir
        ConfigDir       = $cfgSub
        KnotsDir        = $knotsDir
        LogsDir         = $logsDir
        SubmitBlocksDir = (Join-Path $logsDir 'submitted_blocks')
        StateEnv        = (Join-Path $cfgSub 'state.env')
        GatewayJson     = (Join-Path $cfgSub 'datum_gateway_config.json')
        PoolsJson       = (Join-Path $cfgSub 'pools.json')
        PresetDir       = (Join-Path $cfgSub 'template-presets')
        BitcoinConf     = (Join-Path $knotsDir 'bitcoin.conf')
        CookieFile      = (Join-Path $knotsDir '.cookie')
        GatewayLog      = (Join-Path $logsDir 'ratum-gateway.log')
        KnotsLog        = (Join-Path $knotsDir 'debug.log')
        TunnelLog       = (Join-Path $logsDir 'arc-tunnel.log')
    }
}

function Get-ArcLiveNodeSnapshot {
    param(
        [PSCustomObject]$Paths,
        [hashtable]$State
    )
    $nodeRunning = $false
    $gwRunning = $false
    $stratumReady = $false
    $ibd = $true
    $blocks = 0
    $headers = 0
    $progress = '0.0000'
    $gwConnected = $false
    $errorCode = ''

    $cliExe = Join-Path $Paths.BinDir 'bitcoin-cli.exe'
    $port = 23334
    if ($State.ContainsKey('ARC_STRATUM_LISTEN_PORT')) {
        $tmpP = 0
        if ([int]::TryParse($State['ARC_STRATUM_LISTEN_PORT'], [ref]$tmpP)) { $port = $tmpP }
    }

    if ((Test-Path -LiteralPath $cliExe -PathType Leaf) -and (Test-Path -LiteralPath $Paths.BitcoinConf -PathType Leaf)) {
        try {
            $raw = & $cliExe "-conf=$($Paths.BitcoinConf)" "-datadir=$($Paths.KnotsDir)" getblockchaininfo 2>$null
            if ($LASTEXITCODE -eq 0 -and -not [string]::IsNullOrEmpty($raw)) {
                $obj = ($raw -join "`n") | ConvertFrom-Json
                $nodeRunning = $true
                if ($null -ne $obj.blocks) { $blocks = [int]$obj.blocks }
                if ($null -ne $obj.headers) { $headers = [int]$obj.headers }
                if ($null -ne $obj.initialblockdownload) { $ibd = [bool]$obj.initialblockdownload }
                if ($null -ne $obj.verificationprogress) {
                    $progress = ([double]$obj.verificationprogress).ToString('0.0000', [System.Globalization.CultureInfo]::InvariantCulture)
                }
            }
        } catch {
            $null = $_
        }
    }

    # Check gateway local API (127.0.0.1:7152).
    try {
        $client = New-Object System.Net.Sockets.TcpClient
        try {
            $ar = $client.BeginConnect('127.0.0.1', 7152, $null, $null)
            if ($ar.AsyncWaitHandle.WaitOne(1000, $false)) {
                $client.EndConnect($ar)
                $gwRunning = $true
                $gwConnected = $nodeRunning
            }
        } finally {
            try { $client.Close() } catch { $null = $_ }
        }
    } catch {
        $null = $_
    }

    if ($gwRunning) {
        $stratumReady = Test-ArcStratumLocal -HostName '127.0.0.1' -Port $port -TimeoutSec 2
    }

    if (-not $nodeRunning) {
        $errorCode = 'knots_stopped'
    } elseif (-not $gwRunning) {
        $errorCode = 'gateway_stopped'
    } elseif ($ibd) {
        $errorCode = 'knots_syncing'
    } elseif (-not $stratumReady) {
        $errorCode = 'stratum_not_ready'
    }

    return [PSCustomObject]@{
        NodeRunning      = $nodeRunning
        GatewayRunning   = $gwRunning
        GatewayConnected = $gwConnected
        StratumReady     = $stratumReady
        Ibd              = $ibd
        Blocks           = $blocks
        Headers          = $headers
        Progress         = $progress
        ErrorCode        = $errorCode
    }
}

function Invoke-ArcCmdStatus {
    param(
        [PSCustomObject]$Paths,
        [string[]]$CmdArgs = @()
    )
    $asJson = $false
    foreach ($a in $CmdArgs) {
        if ($a -eq '--json' -or $a -eq '-Json') { $asJson = $true }
        elseif ($a -eq '-h' -or $a -eq '--help') {
            Write-Host 'Usage: arc-node status [--json]'
            return 0
        } else {
            Write-ArcCliErr "Unknown status option: $a"
            return 1
        }
    }

    $state = Read-ArcStateEnv -Path $Paths.StateEnv
    $snap = Get-ArcLiveNodeSnapshot -Paths $Paths -State $state

    $telDisabled = ($state['ARC_TELEMETRY_DISABLED'] -eq 'true')
    $pairCode = if ($telDisabled) { '' } else { [string]$state['ARC_NODE_PAIR_CODE'] }
    $addr = [string]$state['ARC_ADDRESS']
    $worker = [string]$state['ARC_WORKER']
    $poolMode = if ($state['ARC_POOL_MODE']) { [string]$state['ARC_POOL_MODE'] } else { 'pool' }
    $hashSource = if ($state['ARC_HASH_SOURCE']) { [string]$state['ARC_HASH_SOURCE'] } else { 'spot-hash' }
    $tunnelMode = if ($state['ARC_TUNNEL_MODE']) { [string]$state['ARC_TUNNEL_MODE'] } else { 'auto' }
    $tunnelEp = [string]$state['ARC_TUNNEL_ENDPOINT']
    $stratumPort = 23334
    if ($state['ARC_STRATUM_LISTEN_PORT']) {
        $tmpP = 0
        if ([int]::TryParse($state['ARC_STRATUM_LISTEN_PORT'], [ref]$tmpP)) { $stratumPort = $tmpP }
    }

    if ($asJson) {
        $payload = New-ArcStatusPayload `
            -PairCode $pairCode `
            -TelemetryDisabled $telDisabled `
            -MinerAddress $addr `
            -WorkerName $worker `
            -PoolMode $poolMode `
            -HashSource $hashSource `
            -StratumListenPort $stratumPort `
            -TunnelMode $tunnelMode `
            -TunnelEndpoint $tunnelEp `
            -NodeRunning $snap.NodeRunning `
            -NodeIbd $snap.Ibd `
            -NodeBlocks $snap.Blocks `
            -NodeHeaders $snap.Headers `
            -NodeProgress $snap.Progress `
            -GatewayRunning $snap.GatewayRunning `
            -GatewayConnected $snap.GatewayConnected `
            -StratumReady $snap.StratumReady `
            -ErrorCode $snap.ErrorCode
        Write-Output $payload
        return 0
    }

    $presetName = if ($state['ARC_TEMPLATE_PRESET_NAME']) { $state['ARC_TEMPLATE_PRESET_NAME'] } else { 'Arc Standard' }
    $feePhrase = Get-ArcDatumFeePhrase -PoolMode $poolMode -PoolsJsonPath $Paths.PoolsJson
    Write-ArcCliInfo 'Arc Node Status (Windows)'
    Write-Host "  Config Dir       : $($Paths.RootDir)"
    Write-Host "  Bitcoin Knots    : $(if ($snap.NodeRunning) { 'RUNNING' } else { 'STOPPED' }) (blocks=$($snap.Blocks)/$($snap.Headers), ibd=$($snap.Ibd), progress=$($snap.Progress))"
    Write-Host "  ratum-gateway    : $(if ($snap.GatewayRunning) { 'RUNNING' } else { 'STOPPED' }) (stratum_ready=$($snap.StratumReady))"
    Write-Host "  Payout Address   : $(if ($addr) { $addr } else { '(not configured)' })"
    Write-Host "  Worker           : $(if ($worker) { $worker } else { '(not configured)' })"
    Write-Host "  Pool Mode        : $poolMode ($feePhrase)"
    Write-Host "  Template Preset  : $presetName"
    Write-Host "  Tunnel / Stratum : mode=$tunnelMode | endpoint=$(if ($tunnelEp) { $tunnelEp } else { "127.0.0.1:$stratumPort" })"
    Write-Host "  Paired Dashboard : $(if ($telDisabled -or -not $pairCode) { 'disabled' } else { "code=$pairCode" })"
    return 0
}

function Invoke-ArcCmdLink {
    param(
        [PSCustomObject]$Paths,
        [string[]]$CmdArgs = @()
    )
    $openFlag = $false
    foreach ($a in $CmdArgs) {
        if ($a -eq '--open' -or $a -eq '-Open') { $openFlag = $true }
        elseif ($a -eq '-h' -or $a -eq '--help') {
            Write-Host 'Usage: arc-node link [--open]'
            return 0
        } else {
            Write-ArcCliErr "Unknown link option: $a"
            return 1
        }
    }

    $state = Read-ArcStateEnv -Path $Paths.StateEnv
    if ($state['ARC_TELEMETRY_DISABLED'] -eq 'true') {
        Write-ArcCliWarn 'Paired telemetry is disabled (--no-telemetry). Re-run install without --no-telemetry to pair.'
        return 1
    }
    $pairCode = [string]$state['ARC_NODE_PAIR_CODE']
    if ([string]::IsNullOrEmpty($pairCode)) {
        Write-ArcCliErr 'No pair code found in state.env. Run install.ps1 first.'
        return 1
    }
    $dashUrl = if ($state['ARC_DASHBOARD_URL']) { [string]$state['ARC_DASHBOARD_URL'] } else { 'https://pool.arcxbt.com' }
    $null = Open-ArcDashboardUrl -PairCode $pairCode -DashboardUrl $dashUrl -ForceOpen:$openFlag -NoBrowser:(-not $openFlag)
    return 0
}

function Invoke-ArcCmdRentalCard {
    param([PSCustomObject]$Paths)
    $state = Read-ArcStateEnv -Path $Paths.StateEnv
    if (-not $state['ARC_ADDRESS']) {
        Write-ArcCliErr "No node configuration found at $($Paths.StateEnv). Run install.ps1 first."
        return 1
    }

    $displayHost = if ($state['ARC_STRATUM_LISTEN_ADDR']) { $state['ARC_STRATUM_LISTEN_ADDR'] } else { '127.0.0.1' }
    $displayPort = if ($state['ARC_STRATUM_LISTEN_PORT']) { $state['ARC_STRATUM_LISTEN_PORT'] } else { '23334' }
    if ($state['ARC_TUNNEL_MODE'] -eq 'custom' -and -not [string]::IsNullOrEmpty($state['ARC_TUNNEL_ENDPOINT'])) {
        $idx = $state['ARC_TUNNEL_ENDPOINT'].LastIndexOf(':')
        $displayHost = $state['ARC_TUNNEL_ENDPOINT'].Substring(0, $idx)
        $displayPort = $state['ARC_TUNNEL_ENDPOINT'].Substring($idx + 1)
    } elseif ($state['ARC_HASH_SOURCE'] -eq 'lan-asic') {
        $displayHost = Get-ArcLanIP
    } elseif ($state['ARC_HASH_SOURCE'] -eq 'spot-hash' -and $state['ARC_TUNNEL_MODE'] -eq 'auto') {
        if (-not [string]::IsNullOrEmpty($state['ARC_TUNNEL_ENDPOINT'])) {
            $idx = $state['ARC_TUNNEL_ENDPOINT'].LastIndexOf(':')
            $displayHost = $state['ARC_TUNNEL_ENDPOINT'].Substring(0, $idx)
            $displayPort = $state['ARC_TUNNEL_ENDPOINT'].Substring($idx + 1)
        } else {
            $displayHost = $script:ArcDefaultTunnelRelayHost
            $displayPort = '<assigned-port>'
        }
    }

    $suffix = if ($state['ARC_ENABLE_CHARITY_SPLIT'] -eq 'true') { '~charity' } else { '' }
    $workerStr = "$($state['ARC_ADDRESS']).$($state['ARC_WORKER'])$suffix"
    $pwHint = if ($state['ARC_MRR_PASSWORD_HINT']) { $state['ARC_MRR_PASSWORD_HINT'] } else { 'x' }
    $poolMode = if ($state['ARC_POOL_MODE']) { $state['ARC_POOL_MODE'] } else { 'pool' }
    $feePhrase = Get-ArcDatumFeePhrase -PoolMode $poolMode -PoolsJsonPath $Paths.PoolsJson

    Write-Host ''
    Write-Host '================================================================================'
    Write-Host '  ARC MINING POOL - SPOT HASH ORDER CARD (MiningRigRentals Blake2b / TideHash)'
    Write-Host '================================================================================'
    Write-Host "  Pool Fee         : $feePhrase"
    Write-Host "  Stratum URL      : stratum+tcp://${displayHost}:${displayPort}"
    Write-Host "  Pool Host        : $displayHost"
    Write-Host "  Port             : $displayPort"
    Write-Host "  Workername       : $workerStr"
    Write-Host "  Password         : $pwHint"
    Write-Host '  Coinbase Maturity: 25,920 blocks (~180.0d nominal / ~194.4d obs., from #979,919)'
    Write-Host ''
    if ($poolMode -ne 'solo') {
        Write-Host (Get-ArcFailoverSummary -PoolMode $poolMode -Worker $workerStr)
    }
    Write-Host '================================================================================'
    return 0
}

function Invoke-ArcCmdVerify {
    param(
        [PSCustomObject]$Paths,
        [string[]]$CmdArgs = @()
    )
    $verifyMode = 'live'
    $verboseFlag = $false
    $i = 0
    while ($i -lt $CmdArgs.Count) {
        $a = $CmdArgs[$i]
        switch ($a) {
            '--mode' {
                if (($i + 1) -ge $CmdArgs.Count) { Write-ArcCliErr 'Missing value for --mode'; return 1 }
                $verifyMode = $CmdArgs[$i + 1]; $i += 2; continue
            }
            '--verbose' { $verboseFlag = $true; $i++; continue }
            '-v' { $verboseFlag = $true; $i++; continue }
            '-h' { Write-Host 'Usage: arc-node verify [--mode live|mock] [--verbose]'; return 0 }
            '--help' { Write-Host 'Usage: arc-node verify [--mode live|mock] [--verbose]'; return 0 }
            default { Write-ArcCliErr "Unknown verify option: $a"; return 1 }
        }
    }
    if ($verifyMode -ne 'live' -and $verifyMode -ne 'mock') {
        Write-ArcCliErr "Invalid verify mode: $verifyMode (expected live or mock)"
        return 1
    }

    $state = Read-ArcStateEnv -Path $Paths.StateEnv
    $failures = 0
    Write-ArcCliInfo "Pre-Spend Flight Check (mode=$verifyMode)"

    # Stage 1: Payout address & config invariants
    $s1 = $true
    if ([string]::IsNullOrEmpty($state['ARC_ADDRESS'])) {
        Write-ArcCliErr '  [1/6] FAIL: ARC_ADDRESS missing in state.env'
        $s1 = $false
    } else {
        $ac = Test-ArcAddress -Address $state['ARC_ADDRESS']
        if (-not $ac.Valid) { $s1 = $false }
    }
    if (-not (Test-Path -LiteralPath $Paths.BitcoinConf -PathType Leaf)) {
        Write-ArcCliErr "  [1/6] FAIL: bitcoin.conf missing at $($Paths.BitcoinConf)"
        $s1 = $false
    } else {
        $bc = [System.IO.File]::ReadAllText($Paths.BitcoinConf)
        if ($bc -notmatch 'blockmaxweight=785000' -or $bc -notmatch 'blockreservedweight=66000' -or $bc -notmatch 'rpcbind=127\.0\.0\.1') {
            Write-ArcCliErr '  [1/6] FAIL: bitcoin.conf missing required RDTS or loopback RPC invariants'
            $s1 = $false
        }
        if (($bc -match 'prune=[1-9]') -and ($bc -match '(?m)^txindex=1')) {
            Write-ArcCliErr '  [1/6] FAIL: txindex=1 emitted alongside prune > 0'
            $s1 = $false
        }
    }
    if (-not (Test-Path -LiteralPath $Paths.GatewayJson -PathType Leaf)) {
        Write-ArcCliErr "  [1/6] FAIL: datum_gateway_config.json missing at $($Paths.GatewayJson)"
        $s1 = $false
    } else {
        $gwRaw = [System.IO.File]::ReadAllText($Paths.GatewayJson)
        if ($gwRaw -notmatch '"listen_addr"\s*:\s*"127\.0\.0\.1"' -or $gwRaw -notmatch '"require_address_username"\s*:\s*true') {
            Write-ArcCliErr '  [1/6] FAIL: datum_gateway_config.json missing loopback API or require_address_username invariant'
            $s1 = $false
        }
    }
    if ($s1) { Write-ArcCliOk '  [1/6] Config & Zero-Key Payout Address invariants' } else { $failures++ }

    # Stage 2: Pool pubkey / solo guard
    $poolMode = if ($state['ARC_POOL_MODE']) { $state['ARC_POOL_MODE'] } else { 'pool' }
    $pubkey = [string]$state['ARC_POOL_PUBKEY']
    $s2 = Test-ArcPoolPubkey -PoolMode $poolMode -Pubkey $pubkey -DryRun:($verifyMode -eq 'mock')
    if ($s2) { Write-ArcCliOk "  [2/6] DATUM Pool configuration ($poolMode)" } else { $failures++ }

    # Stage 3: VC++ runtime & binary availability
    $vcOk = Test-ArcVcRuntime
    $s3 = $true
    if ($verifyMode -eq 'live') {
        foreach ($exe in @('bitcoind.exe', 'bitcoin-cli.exe', 'ratum-gateway.exe')) {
            if (-not (Test-Path -LiteralPath (Join-Path $Paths.BinDir $exe) -PathType Leaf)) {
                Write-ArcCliErr "  [3/6] FAIL: missing binary $exe in $($Paths.BinDir)"
                $s3 = $false
            }
        }
        if (-not $vcOk) {
            Write-ArcCliErr '  [3/6] FAIL: vcruntime140.dll not found (required by ratum-gateway.exe)'
            $s3 = $false
        }
    }
    if ($s3) { Write-ArcCliOk '  [3/6] Runtime binaries & VC++ runtime check' } else { $failures++ }

    # Stage 4: Local Knots RPC & sync state
    if ($verifyMode -eq 'mock') {
        Write-ArcCliOk '  [4/6] Local Bitcoin Knots RPC & sync check (mock PASS)'
    } else {
        $snap = Get-ArcLiveNodeSnapshot -Paths $Paths -State $state
        if ($snap.NodeRunning -and (-not $snap.Ibd)) {
            Write-ArcCliOk "  [4/6] Local Bitcoin Knots synced (blocks=$($snap.Blocks))"
        } else {
            Write-ArcCliErr "  [4/6] FAIL: Bitcoin Knots not synced yet (running=$($snap.NodeRunning), ibd=$($snap.Ibd), blocks=$($snap.Blocks))"
            $failures++
        }
    }

    # Stage 5: Local Stratum mining.subscribe probe
    $port = 23334
    if ($state['ARC_STRATUM_LISTEN_PORT']) {
        $tmpP = 0
        if ([int]::TryParse($state['ARC_STRATUM_LISTEN_PORT'], [ref]$tmpP)) { $port = $tmpP }
    }
    if ($verifyMode -eq 'mock') {
        Write-ArcCliOk "  [5/6] Local Stratum mining.subscribe on 127.0.0.1:$port (mock PASS)"
    } else {
        if (Test-ArcStratumLocal -HostName '127.0.0.1' -Port $port -TimeoutSec 3) {
            Write-ArcCliOk "  [5/6] Local Stratum mining.subscribe on 127.0.0.1:$port"
        } else {
            Write-ArcCliErr "  [5/6] FAIL: ratum-gateway did not respond to mining.subscribe on 127.0.0.1:$port"
            $failures++
        }
    }

    # Stage 6: External spot-hash reachability
    $tunnelMode = if ($state['ARC_TUNNEL_MODE']) { $state['ARC_TUNNEL_MODE'] } else { 'none' }
    $tunnelEp = [string]$state['ARC_TUNNEL_ENDPOINT']
    if ($verifyMode -eq 'mock') {
        Write-ArcCliOk "  [6/6] External spot-hash reachability (tunnel=$tunnelMode, mock PASS)"
    } elseif ($tunnelMode -eq 'custom' -and -not [string]::IsNullOrEmpty($tunnelEp)) {
        $idx = $tunnelEp.LastIndexOf(':')
        $eh = $tunnelEp.Substring(0, $idx)
        $ep = [int]$tunnelEp.Substring($idx + 1)
        if (Test-ArcTcpExternal -HostName $eh -Port $ep -TimeoutSec 4) {
            Write-ArcCliOk "  [6/6] External TCP reachability confirmed for $tunnelEp"
        } else {
            Write-ArcCliErr "  [6/6] FAIL: External TCP probe to $tunnelEp failed"
            $failures++
        }
    } else {
        Write-ArcCliOk "  [6/6] External reachability mode=$tunnelMode (no custom public port configured)"
    }

    if ($verboseFlag) {
        Write-Host "  Verbose summary: config_dir=$($Paths.RootDir), failures=$failures"
    }

    if ($failures -gt 0) {
        Write-ArcCliErr "Pre-Spend Flight Check FAILED ($failures check(s) failed). Do NOT rent spot hash yet."
        return 1
    }
    Write-ArcCliOk 'Pre-Spend Flight Check PASSED (6/6). Ready for Sovereign Hashrate.'
    return 0
}

function Invoke-ArcCmdWatch {
    param(
        [PSCustomObject]$Paths,
        [string[]]$CmdArgs = @()
    )
    $once = $false
    $intervalSec = 60
    $i = 0
    while ($i -lt $CmdArgs.Count) {
        $a = $CmdArgs[$i]
        switch ($a) {
            '--once' { $once = $true; $i++; continue }
            '--interval' {
                if (($i + 1) -ge $CmdArgs.Count) { Write-ArcCliErr 'Missing value for --interval'; return 1 }
                $tmpI = 60
                if (-not [int]::TryParse($CmdArgs[$i + 1], [ref]$tmpI) -or $tmpI -lt 10) {
                    Write-ArcCliErr 'Invalid --interval (minimum 10 seconds)'; return 1
                }
                $intervalSec = $tmpI; $i += 2; continue
            }
            '-h' { Write-Host 'Usage: arc-node watch [--once] [--interval <sec>]'; return 0 }
            '--help' { Write-Host 'Usage: arc-node watch [--once] [--interval <sec>]'; return 0 }
            default { Write-ArcCliErr "Unknown watch option: $a"; return 1 }
        }
    }

    while ($true) {
        $state = Read-ArcStateEnv -Path $Paths.StateEnv
        if ($state['ARC_TELEMETRY_DISABLED'] -eq 'true') {
            Write-ArcCliWarn 'Paired telemetry is disabled (--no-telemetry); watch exiting cleanly.'
            return 0
        }
        $snap = Get-ArcLiveNodeSnapshot -Paths $Paths -State $state
        $port = 23334
        if ($state['ARC_STRATUM_LISTEN_PORT']) {
            $tmpP = 0
            if ([int]::TryParse($state['ARC_STRATUM_LISTEN_PORT'], [ref]$tmpP)) { $port = $tmpP }
        }
        $null = Send-ArcNodeStatus `
            -DashboardUrl $(if ($state['ARC_DASHBOARD_URL']) { $state['ARC_DASHBOARD_URL'] } else { 'https://pool.arcxbt.com' }) `
            -PairCode ([string]$state['ARC_NODE_PAIR_CODE']) `
            -StatusToken ([string]$state['ARC_NODE_STATUS_TOKEN']) `
            -MinerAddress ([string]$state['ARC_ADDRESS']) `
            -WorkerName ([string]$state['ARC_WORKER']) `
            -PoolMode $(if ($state['ARC_POOL_MODE']) { $state['ARC_POOL_MODE'] } else { 'pool' }) `
            -HashSource $(if ($state['ARC_HASH_SOURCE']) { $state['ARC_HASH_SOURCE'] } else { 'spot-hash' }) `
            -StratumListenPort $port `
            -TunnelMode $(if ($state['ARC_TUNNEL_MODE']) { $state['ARC_TUNNEL_MODE'] } else { 'auto' }) `
            -TunnelEndpoint ([string]$state['ARC_TUNNEL_ENDPOINT']) `
            -NodeRunning $snap.NodeRunning `
            -NodeIbd $snap.Ibd `
            -NodeBlocks $snap.Blocks `
            -NodeHeaders $snap.Headers `
            -NodeProgress $snap.Progress `
            -GatewayRunning $snap.GatewayRunning `
            -GatewayConnected $snap.GatewayConnected `
            -StratumReady $snap.StratumReady `
            -ErrorCode $snap.ErrorCode
        if ($once) { return 0 }
        Start-Sleep -Seconds $intervalSec
    }
}

function Invoke-ArcCmdPreset {
    param(
        [PSCustomObject]$Paths,
        [string[]]$CmdArgs = @()
    )
    if ($CmdArgs.Count -eq 0) {
        Write-Host 'Usage: arc-node preset <list|show <id>|set <id> [--config <path>]>'
        return 0
    }
    $sub = $CmdArgs[0]
    $presetDir = Get-ArcPresetDir -OverrideDir $Paths.PresetDir
    switch ($sub) {
        'list' {
            $state = Read-ArcStateEnv -Path $Paths.StateEnv
            $active = if ($state['ARC_TEMPLATE_PRESET_ID']) { $state['ARC_TEMPLATE_PRESET_ID'] } else { 'arc-standard' }
            foreach ($row in (Get-ArcPresetList -PresetDir $presetDir)) {
                $marker = if ($row.Id -eq $active) { '*' } else { ' ' }
                Write-Host ("{0} {1,-16} {2} - {3}" -f $marker, $row.Id, $row.Name, $row.Description)
            }
            return 0
        }
        'show' {
            $targetId = if ($CmdArgs.Count -ge 2) { $CmdArgs[1] } else {
                $state = Read-ArcStateEnv -Path $Paths.StateEnv
                if ($state['ARC_TEMPLATE_PRESET_ID']) { $state['ARC_TEMPLATE_PRESET_ID'] } else { 'arc-standard' }
            }
            $txt = Show-ArcPreset -PresetId $targetId -PresetDir $presetDir
            if ($null -eq $txt) { return 1 }
            Write-Output $txt
            return 0
        }
        'set' {
            if ($CmdArgs.Count -lt 2) { Write-ArcCliErr 'Usage: arc-node preset set <id> [--config <path>]'; return 1 }
            $targetId = $CmdArgs[1]
            $customPath = ''
            if ($CmdArgs.Count -ge 4 -and $CmdArgs[2] -eq '--config') { $customPath = $CmdArgs[3] }
            $resolved = Resolve-ArcPreset -PresetId $targetId -CustomPath $customPath -PresetDir $presetDir
            if ($null -eq $resolved) { return 1 }

            $state = Read-ArcStateEnv -Path $Paths.StateEnv
            if ($targetId -eq 'custom') {
                New-ArcPrivateDirectory -Path $Paths.PresetDir
                $destCustom = Join-Path $Paths.PresetDir 'custom.json'
                Write-ArcPrivateUtf8File -Path $destCustom -Content ([System.IO.File]::ReadAllText($customPath))
                $activeFile = $destCustom
            } else {
                $activeFile = $resolved.File
            }
            $state['ARC_TEMPLATE_PRESET_ID'] = $resolved.Id
            $state['ARC_TEMPLATE_PRESET_NAME'] = $resolved.Name

            $pruneMb = if ($state['ARC_PRUNE_MB']) { [int]$state['ARC_PRUNE_MB'] } else { 5500 }
            $dbcacheMb = if ($state['ARC_DBCACHE_MB']) { [int]$state['ARC_DBCACHE_MB'] } else { 256 }
            $par = if ($state['ARC_PAR']) { [int]$state['ARC_PAR'] } else { 2 }
            $maxMem = if ($state['ARC_MAXMEMPOOL_MB']) { [int]$state['ARC_MAXMEMPOOL_MB'] } else { 150 }
            $maxConn = if ($state['ARC_MAXCONNECTIONS']) { [int]$state['ARC_MAXCONNECTIONS'] } else { 16 }
            $txIdx = if ($state['ARC_TXINDEX']) { [int]$state['ARC_TXINDEX'] } else { 0 }
            $modeVal = if ($state['ARC_MODE']) { $state['ARC_MODE'] } else { 'local' }

            $ok = Write-ArcBitcoinConf `
                -OutputPath $Paths.BitcoinConf `
                -PruneMb $pruneMb -DbcacheMb $dbcacheMb -Par $par `
                -MaxMempoolMb $maxMem -MaxConnections $maxConn -TxIndex $txIdx `
                -Mode $modeVal -TemplatePresetFile $activeFile `
                -TemplatePresetId $resolved.Id -TemplatePresetName $resolved.Name
            if (-not $ok) { return 1 }
            Write-ArcStateEnv -OutputPath $Paths.StateEnv -State $state
            Write-ArcCliOk "Updated block-template preset to $($resolved.Name) ($($resolved.Id)). Restart knots to apply: arc-node restart knots"
            return 0
        }
        default {
            Write-ArcCliErr "Unknown preset subcommand: $sub"
            return 1
        }
    }
}

function Invoke-ArcCmdSwitchPool {
    param(
        [PSCustomObject]$Paths,
        [string[]]$CmdArgs = @()
    )
    if ($CmdArgs.Count -eq 0 -or $CmdArgs[0] -eq '-h' -or $CmdArgs[0] -eq '--help') {
        Write-Host 'Usage: arc-node switch-pool <arc|convoy|solo|custom> [--host <h>] [--port <p>] [--pubkey <hex>] [--url <u>] [--dry-run]'
        return 0
    }

    $target = $CmdArgs[0].ToLowerInvariant()
    $hostArg = ''
    $portArg = 0
    $pubkeyArg = ''
    $urlArg = ''
    $dryRun = $false
    $i = 1
    while ($i -lt $CmdArgs.Count) {
        $a = $CmdArgs[$i]
        switch ($a) {
            '--host' { $hostArg = $CmdArgs[$i + 1]; $i += 2; continue }
            '--port' { $portArg = [int]$CmdArgs[$i + 1]; $i += 2; continue }
            '--pubkey' { $pubkeyArg = $CmdArgs[$i + 1]; $i += 2; continue }
            '--url' { $urlArg = $CmdArgs[$i + 1]; $i += 2; continue }
            '--dry-run' { $dryRun = $true; $i++; continue }
            default { Write-ArcCliErr "Unknown switch-pool option: $a"; return 1 }
        }
    }

    $state = Read-ArcStateEnv -Path $Paths.StateEnv
    if (-not $state['ARC_ADDRESS']) {
        Write-ArcCliErr "No existing state at $($Paths.StateEnv). Run install.ps1 first."
        return 1
    }

    $newMode = 'pool'
    $newHost = ''
    $newPort = 23335
    $newPubkey = ''
    $newUrl = ''

    switch ($target) {
        'arc' {
            $newMode = 'pool'
            $newHost = 'datum.arcxbt.com'
            $newPort = 23335
            $newPubkey = if ($pubkeyArg) { $pubkeyArg } else { Get-ArcPoolsPrimaryField -PoolsJsonPath $Paths.PoolsJson -Field 'pool_pubkey' }
            $newUrl = 'https://pool.arcxbt.com'
        }
        'convoy' {
            $newMode = 'pool'
            $poolsObj = Get-ArcPoolsJsonObject -PoolsJsonPath $Paths.PoolsJson
            $conv = if ($poolsObj -and $poolsObj.profiles -and $poolsObj.profiles.convoy_example) { $poolsObj.profiles.convoy_example } else { $null }
            $newHost = if ($hostArg) { $hostArg } elseif ($conv -and $conv.pool_host) { [string]$conv.pool_host } else { 'datum.convoypool.example' }
            $newPort = if ($portArg -gt 0) { $portArg } elseif ($conv -and $conv.pool_port) { [int]$conv.pool_port } else { 23335 }
            $newPubkey = if ($pubkeyArg) { $pubkeyArg } elseif ($conv -and $conv.pool_pubkey) { [string]$conv.pool_pubkey } else { '' }
            $newUrl = if ($urlArg) { $urlArg } elseif ($conv -and $conv.pool_url) { [string]$conv.pool_url } else { '' }
        }
        'solo' {
            $newMode = 'solo'
            $newHost = ''
            $newPort = 23335
            $newPubkey = ''
            $newUrl = ''
        }
        'custom' {
            if ([string]::IsNullOrEmpty($hostArg) -or $portArg -lt 1 -or [string]::IsNullOrEmpty($pubkeyArg)) {
                Write-ArcCliErr 'switch-pool custom requires --host <h> --port <p> --pubkey <128-hex>.'
                return 1
            }
            $newMode = 'pool'
            $newHost = $hostArg
            $newPort = $portArg
            $newPubkey = $pubkeyArg
            $newUrl = $urlArg
        }
        default {
            Write-ArcCliErr "Unknown pool target: $target (expected arc, convoy, solo, or custom)"
            return 1
        }
    }

    if (-not (Test-ArcPoolPubkey -PoolMode $newMode -Pubkey $newPubkey -DryRun:$dryRun)) {
        return 1
    }
    if ($dryRun) {
        Write-ArcCliOk "Dry-run: would switch pool to $target (mode=$newMode, host=$newHost, port=$newPort)."
        return 0
    }

    $preserveAdmin = ''
    if (Test-Path -LiteralPath $Paths.GatewayJson -PathType Leaf) {
        $raw = [System.IO.File]::ReadAllText($Paths.GatewayJson)
        if ($raw -match '"admin_password"\s*:\s*"([0-9a-fA-F]{48})"') { $preserveAdmin = $Matches[1] }
    }

    $state['ARC_POOL_MODE'] = $newMode
    $state['ARC_POOL_HOST'] = $newHost
    $state['ARC_POOL_PORT'] = [string]$newPort
    $state['ARC_POOL_PUBKEY'] = $newPubkey
    if (-not [string]::IsNullOrEmpty($newUrl)) { $state['ARC_POOL_URL'] = $newUrl }

    $okGw = Write-ArcGatewayConfig `
        -OutputPath $Paths.GatewayJson `
        -PoolAddress ([string]$state['ARC_ADDRESS']) `
        -CookieFile $Paths.CookieFile `
        -SubmitBlocksDir $Paths.SubmitBlocksDir `
        -LogFile $Paths.GatewayLog `
        -StratumListenAddr $(if ($state['ARC_STRATUM_LISTEN_ADDR']) { $state['ARC_STRATUM_LISTEN_ADDR'] } else { '127.0.0.1' }) `
        -StratumListenPort $(if ($state['ARC_STRATUM_LISTEN_PORT']) { [int]$state['ARC_STRATUM_LISTEN_PORT'] } else { 23334 }) `
        -VardiffMin $(if ($state['ARC_VARDIFF_MIN']) { [int]$state['ARC_VARDIFF_MIN'] } else { 65536 }) `
        -PoolMode $newMode `
        -PoolHost $newHost `
        -PoolPort $newPort `
        -PoolPubkey $newPubkey `
        -PoolUrl ([string]$state['ARC_POOL_URL']) `
        -WorkerName ([string]$state['ARC_WORKER']) `
        -EnableCharitySplit ($state['ARC_ENABLE_CHARITY_SPLIT'] -eq 'true') `
        -CharityAddress ([string]$state['ARC_CHARITY_ADDRESS']) `
        -PreserveAdminHex $preserveAdmin
    if (-not $okGw) { return 1 }

    Write-ArcStateEnv -OutputPath $Paths.StateEnv -State $state
    Write-ArcCliOk "Switched DATUM gateway to '$target' (mode=$newMode). Restart gateway to apply: arc-node restart gateway"
    return 0
}

function Invoke-ArcCmdSetTunnel {
    param(
        [PSCustomObject]$Paths,
        [string[]]$CmdArgs = @()
    )
    if ($CmdArgs.Count -eq 0 -or $CmdArgs[0] -eq '-h' -or $CmdArgs[0] -eq '--help') {
        Write-Host 'Usage: arc-node set-tunnel [<host:port> | --ngrok | --clear]'
        return 0
    }
    $state = Read-ArcStateEnv -Path $Paths.StateEnv
    $arg = $CmdArgs[0]
    $port = if ($state['ARC_STRATUM_LISTEN_PORT']) { [int]$state['ARC_STRATUM_LISTEN_PORT'] } else { 23334 }

    if ($arg -eq '--clear') {
        $state['ARC_TUNNEL_MODE'] = 'none'
        $state['ARC_TUNNEL_ENDPOINT'] = ''
        $null = Set-ArcTunnelConfig -TunnelMode 'none' -TunnelEndpoint '' -ConfigDir $Paths.RootDir -BinDir $Paths.BinDir -StratumPort $port
        Write-ArcStateEnv -OutputPath $Paths.StateEnv -State $state
        Write-ArcCliOk 'Cleared tunnel endpoint (mode=none).'
        return 0
    }

    $ep = $arg
    if ($arg -eq '--ngrok') {
        try {
            $resp = Invoke-RestMethod -Uri 'http://127.0.0.1:4040/api/tunnels' -TimeoutSec 3 -UseBasicParsing -ErrorAction Stop
            $tcp = $resp.tunnels | Where-Object { $_.proto -eq 'tcp' } | Select-Object -First 1
            if ($null -eq $tcp -or [string]::IsNullOrEmpty($tcp.public_url)) {
                Write-ArcCliErr 'No active ngrok TCP tunnel found at http://127.0.0.1:4040/api/tunnels.'
                return 1
            }
            $ep = ([string]$tcp.public_url) -replace '^tcp://', ''
        } catch {
            Write-ArcCliErr "Unable to query local ngrok API at 127.0.0.1:4040 ($($_.Exception.Message))."
            return 1
        }
    }

    if (-not $ep.Contains(':')) {
        Write-ArcCliErr "Invalid tunnel endpoint: $ep (expected host:port)"
        return 1
    }
    $idx = $ep.LastIndexOf(':')
    $h = $ep.Substring(0, $idx)
    $p = $ep.Substring($idx + 1)
    if (-not (Test-ArcValidHost -HostName $h) -or -not (Test-ArcValidPort -Port $p)) {
        Write-ArcCliErr "Invalid tunnel endpoint: $ep"
        return 1
    }

    $state['ARC_TUNNEL_MODE'] = 'custom'
    $state['ARC_TUNNEL_ENDPOINT'] = $ep
    if (-not (Set-ArcTunnelConfig -TunnelMode 'custom' -TunnelEndpoint $ep -ConfigDir $Paths.RootDir -BinDir $Paths.BinDir -StratumPort $port)) {
        return 1
    }
    Write-ArcStateEnv -OutputPath $Paths.StateEnv -State $state
    Write-ArcCliOk "Configured custom tunnel endpoint: $ep"
    return 0
}

function Invoke-ArcCmdLog {
    param(
        [PSCustomObject]$Paths,
        [string[]]$CmdArgs = @()
    )
    $target = 'gateway'
    $lines = 50
    $follow = $false
    $i = 0
    while ($i -lt $CmdArgs.Count) {
        $a = $CmdArgs[$i]
        switch ($a) {
            '--lines' { $lines = [int]$CmdArgs[$i + 1]; $i += 2; continue }
            '-n' { $lines = [int]$CmdArgs[$i + 1]; $i += 2; continue }
            '--follow' { $follow = $true; $i++; continue }
            '-f' { $follow = $true; $i++; continue }
            '-h' { Write-Host 'Usage: arc-node logs [knots|gateway|tunnel|all] [--lines <n>] [--follow]'; return 0 }
            '--help' { Write-Host 'Usage: arc-node logs [knots|gateway|tunnel|all] [--lines <n>] [--follow]'; return 0 }
            default { $target = $a; $i++; continue }
        }
    }

    $logFile = switch ($target) {
        'knots' { $Paths.KnotsLog }
        'gateway' { $Paths.GatewayLog }
        'tunnel' { $Paths.TunnelLog }
        default { $Paths.GatewayLog }
    }

    if (-not (Test-Path -LiteralPath $logFile -PathType Leaf)) {
        Write-ArcCliWarn "Log file not found yet: $logFile"
        return 0
    }

    if ($follow) {
        Get-Content -LiteralPath $logFile -Tail $lines -Wait
    } else {
        Get-Content -LiteralPath $logFile -Tail $lines
    }
    return 0
}

function Invoke-ArcCmdUpdate {
    param(
        [PSCustomObject]$Paths,
        [string[]]$CmdArgs = @()
    )
    $checkOnly = $false
    foreach ($a in $CmdArgs) {
        if ($a -eq '--check') { $checkOnly = $true }
        elseif ($a -eq '-h' -or $a -eq '--help') { Write-Host 'Usage: arc-node update [--check]'; return 0 }
        else { Write-ArcCliErr "Unknown update option: $a"; return 1 }
    }

    $state = Read-ArcStateEnv -Path $Paths.StateEnv
    $latestTag = 'unavailable'
    try {
        Set-ArcTls12Protocol
        $rel = Invoke-RestMethod -Uri 'https://api.github.com/repos/buildquietly11/arc-node-installer/releases/latest' -TimeoutSec 10 -UseBasicParsing -ErrorAction Stop
        if ($rel -and $rel.tag_name) { $latestTag = [string]$rel.tag_name }
    } catch {
        $null = $_
    }

    Write-ArcCliInfo 'Arc Node Version Check (Windows)'
    Write-Host "  Installed Knots    : $(if ($state['ARC_KNOTS_VERSION']) { $state['ARC_KNOTS_VERSION'] } else { 'unknown' }) (pinned: $($script:ArcKnotsVersion))"
    Write-Host "  Installed Gateway  : v$(if ($state['ARC_RATUM_VERSION']) { $state['ARC_RATUM_VERSION'] } else { 'unknown' }) (pinned: v$($script:ArcRatumVersion))"
    Write-Host "  Latest Release Tag : $latestTag"
    if ($checkOnly) { return 0 }

    $knots = Get-ArcKnotsAsset -Os 'windows' -Arch 'x86_64'
    $ratum = Get-ArcRatumAsset -Os 'windows' -Arch 'x86_64'
    Write-ArcCliInfo "Refreshing verified binaries in $($Paths.BinDir) (preserving knots\ chainstate and config\)..."
    if (-not (Invoke-ArcDownloadAndVerify -Url $knots.Url -Filename $knots.Filename -ExpectedSha256 $knots.Sha256 -DestDir $Paths.BinDir -WantedBinaries @('bitcoind.exe', 'bitcoin-cli.exe'))) {
        return 1
    }
    if (-not (Invoke-ArcDownloadAndVerify -Url $ratum.Url -Filename $ratum.Filename -ExpectedSha256 $ratum.Sha256 -DestDir $Paths.BinDir -WantedBinaries @('ratum-gateway.exe'))) {
        return 1
    }
    $null = Invoke-ArcServiceAction -Action 'restart' -Target 'all' -ConfigDir $Paths.RootDir
    Write-ArcCliOk 'Binaries updated atomically; chainstate and configuration preserved.'
    return 0
}

function Invoke-ArcCmdUninstall {
    param(
        [PSCustomObject]$Paths,
        [string[]]$CmdArgs = @()
    )
    $purgeData = $false
    $assumeYes = $false
    foreach ($a in $CmdArgs) {
        if ($a -eq '--purge-data') { $purgeData = $true }
        elseif ($a -eq '--yes' -or $a -eq '-y') { $assumeYes = $true }
        elseif ($a -eq '-h' -or $a -eq '--help') { Write-Host 'Usage: arc-node uninstall [--purge-data] [--yes]'; return 0 }
        else { Write-ArcCliErr "Unknown uninstall option: $a"; return 1 }
    }

    if (-not (Test-ArcSafeConfigDir -RawPath $Paths.RootDir)) { return 1 }

    # Require at least one ArcXBT installation marker before removing anything.
    $hasMarker = (Test-Path -LiteralPath $Paths.StateEnv -PathType Leaf) -or
                 (Test-Path -LiteralPath $Paths.GatewayJson -PathType Leaf) -or
                 (Test-Path -LiteralPath $Paths.BitcoinConf -PathType Leaf) -or
                 (Test-Path -LiteralPath (Join-Path $Paths.BinDir 'arc-node.ps1') -PathType Leaf)
    if (-not $hasMarker) {
        Write-ArcCliErr "Refusing uninstall: $($Paths.RootDir) does not appear to be an ArcXBT installation directory."
        return 1
    }

    if ($purgeData -and (-not $assumeYes)) {
        if ([Environment]::UserInteractive -and (-not [Console]::IsInputRedirected)) {
            Write-ArcCliWarn "You requested --purge-data, which permanently deletes $($Paths.KnotsDir) (blockchain data)."
            $confirm = (Read-Host '  Type DELETE to confirm purging blockchain data').Trim()
            if ($confirm -cne 'DELETE') {
                Write-ArcCliErr 'Aborted uninstall (--purge-data confirmation not given).'
                return 1
            }
        } else {
            Write-ArcCliErr 'Refusing --purge-data in non-interactive mode without --yes.'
            return 1
        }
    }

    $null = Invoke-ArcServiceAction -Action 'remove' -Target 'all' -ConfigDir $Paths.RootDir

    foreach ($binFile in @('bitcoind.exe', 'bitcoin-cli.exe', 'ratum-gateway.exe', 'arc-tunnel.exe', 'arc-node.ps1', 'arc-node.cmd')) {
        $p = Join-Path $Paths.BinDir $binFile
        if (Test-Path -LiteralPath $p -PathType Leaf) {
            Remove-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue
        }
    }
    foreach ($rmDir in @($Paths.ConfigDir, $Paths.LogsDir, (Join-Path $Paths.RootDir 'lib'))) {
        if (Test-Path -LiteralPath $rmDir -PathType Container) {
            Remove-Item -LiteralPath $rmDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
    if ((Test-Path -LiteralPath $Paths.BinDir -PathType Container) -and (@(Get-ChildItem -LiteralPath $Paths.BinDir -Force).Count -eq 0)) {
        Remove-Item -LiteralPath $Paths.BinDir -Force -ErrorAction SilentlyContinue
    }

    if ($purgeData) {
        if (Test-Path -LiteralPath $Paths.KnotsDir -PathType Container) {
            Remove-Item -LiteralPath $Paths.KnotsDir -Recurse -Force -ErrorAction SilentlyContinue
        }
        if ((Test-Path -LiteralPath $Paths.RootDir -PathType Container) -and (@(Get-ChildItem -LiteralPath $Paths.RootDir -Force).Count -eq 0)) {
            Remove-Item -LiteralPath $Paths.RootDir -Force -ErrorAction SilentlyContinue
        }
        Write-ArcCliOk "Uninstalled Arc Node and purged blockchain data ($($Paths.KnotsDir))."
    } else {
        Write-ArcCliOk 'Uninstalled Arc Node scheduled tasks, binaries, and configs.'
        Write-ArcCliInfo "Blockchain data preserved at: $($Paths.KnotsDir)"
    }
    return 0
}

function Invoke-ArcCliMain {
    param([string[]]$RawArgs = @())

    $configDirOverride = ''
    $subcmd = ''
    $rest = New-Object System.Collections.Generic.List[string]

    $i = 0
    while ($i -lt $RawArgs.Count) {
        $a = [string]$RawArgs[$i]
        if (($a -eq '--config-dir' -or $a -eq '-ConfigDir') -and [string]::IsNullOrEmpty($subcmd)) {
            if (($i + 1) -ge $RawArgs.Count) { Write-ArcCliErr 'Missing value for --config-dir'; return 1 }
            $configDirOverride = [string]$RawArgs[$i + 1]
            $i += 2
            continue
        }
        if (($a -eq '-h' -or $a -eq '--help') -and [string]::IsNullOrEmpty($subcmd)) {
            Show-ArcCliUsage
            return 0
        }
        if ([string]::IsNullOrEmpty($subcmd)) {
            $subcmd = $a.ToLowerInvariant()
        } else {
            $rest.Add($a)
        }
        $i++
    }

    if ([string]::IsNullOrEmpty($subcmd)) {
        Show-ArcCliUsage
        return 0
    }

    if (-not (Import-ArcCliLib -ConfigDir $configDirOverride)) {
        return 1
    }

    $paths = Get-ArcCliPath -OverrideConfigDir $configDirOverride
    if ($null -eq $paths) { return 1 }

    $restArr = $rest.ToArray()
    switch ($subcmd) {
        'status' { return (Invoke-ArcCmdStatus -Paths $paths -CmdArgs $restArr) }
        'link' { return (Invoke-ArcCmdLink -Paths $paths -CmdArgs $restArr) }
        'rental-card' { return (Invoke-ArcCmdRentalCard -Paths $paths) }
        'verify' { return (Invoke-ArcCmdVerify -Paths $paths -CmdArgs $restArr) }
        'watch' { return (Invoke-ArcCmdWatch -Paths $paths -CmdArgs $restArr) }
        'preset' { return (Invoke-ArcCmdPreset -Paths $paths -CmdArgs $restArr) }
        'switch-pool' { return (Invoke-ArcCmdSwitchPool -Paths $paths -CmdArgs $restArr) }
        'set-tunnel' { return (Invoke-ArcCmdSetTunnel -Paths $paths -CmdArgs $restArr) }
        'logs' { return (Invoke-ArcCmdLog -Paths $paths -CmdArgs $restArr) }
        'update' { return (Invoke-ArcCmdUpdate -Paths $paths -CmdArgs $restArr) }
        'uninstall' { return (Invoke-ArcCmdUninstall -Paths $paths -CmdArgs $restArr) }
        'start' {
            $t = if ($restArr.Count -gt 0) { $restArr[0] } else { 'all' }
            if (Invoke-ArcServiceAction -Action 'start' -Target $t -ConfigDir $paths.RootDir) { return 0 } else { return 1 }
        }
        'stop' {
            $t = if ($restArr.Count -gt 0) { $restArr[0] } else { 'all' }
            if (Invoke-ArcServiceAction -Action 'stop' -Target $t -ConfigDir $paths.RootDir) { return 0 } else { return 1 }
        }
        'restart' {
            $t = if ($restArr.Count -gt 0) { $restArr[0] } else { 'all' }
            if (Invoke-ArcServiceAction -Action 'restart' -Target $t -ConfigDir $paths.RootDir) { return 0 } else { return 1 }
        }
        default {
            Write-ArcCliErr "Unknown command: $subcmd"
            Show-ArcCliUsage
            return 1
        }
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    $exitCode = Invoke-ArcCliMain -RawArgs $args
    exit $exitCode
}
