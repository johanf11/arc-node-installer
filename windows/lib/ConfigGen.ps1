# windows/lib/ConfigGen.ps1 - Generate user-private UTF-8 (no BOM) bitcoin.conf,
# datum_gateway_config.json (iohzrd/ratum v0.1.74 gateway/src/config.rs), and state.env.
# Compatible with Windows PowerShell 5.1+ and PowerShell 7+. Safe to dot-source.

if ($script:_ArcLibConfigGenLoaded -eq $true) {
    return
}
$script:_ArcLibConfigGenLoaded = $true

$script:ArcPlaceholderPoolPubkey = 'REPLACE_WITH_128_HEX_ARC_RATUM_PRIME_PUBKEY'

function ConvertTo-ArcJsonString {
    param(
        [AllowEmptyString()]
        [string]$Value = ''
    )
    $sb = New-Object System.Text.StringBuilder
    for ($i = 0; $i -lt $Value.Length; $i++) {
        $ch = $Value[$i]
        $code = [int][char]$ch
        if ($ch -eq '\') { [void]$sb.Append('\\') }
        elseif ($ch -eq '"') { [void]$sb.Append('\"') }
        elseif ($code -eq 8) { [void]$sb.Append('\b') }
        elseif ($code -eq 9) { [void]$sb.Append('\t') }
        elseif ($code -eq 10) { [void]$sb.Append('\n') }
        elseif ($code -eq 12) { [void]$sb.Append('\f') }
        elseif ($code -eq 13) { [void]$sb.Append('\r') }
        elseif ($code -lt 32) { [void]$sb.Append(('\u{0:x4}' -f $code)) }
        else { [void]$sb.Append($ch) }
    }
    return $sb.ToString()
}

function Set-ArcPrivateAcl {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,
        [switch]$IsDirectory
    )
    if (-not (Test-Path -LiteralPath $Path)) {
        return
    }

    $onWindows = ($PSVersionTable.PSEdition -eq 'Desktop') -or
                 (($null -ne $IsWindows) -and [bool]$IsWindows) -or
                 ([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT)

    if ($onWindows) {
        try {
            $acl = Get-Acl -LiteralPath $Path
            $acl.SetAccessRuleProtection($true, $false)
            foreach ($rule in @($acl.Access)) {
                [void]$acl.RemoveAccessRule($rule)
            }
            $userSid = [System.Security.Principal.WindowsIdentity]::GetCurrent().User
            $systemSid = New-Object System.Security.Principal.SecurityIdentifier([System.Security.Principal.WellKnownSidType]::LocalSystemSid, $null)
            $inherit = if ($IsDirectory.IsPresent) {
                [System.Security.AccessControl.InheritanceFlags]::ContainerInherit -bor [System.Security.AccessControl.InheritanceFlags]::ObjectInherit
            } else {
                [System.Security.AccessControl.InheritanceFlags]::None
            }
            $prop = [System.Security.AccessControl.PropagationFlags]::None
            $allow = [System.Security.AccessControl.AccessControlType]::Allow
            $full = [System.Security.AccessControl.FileSystemRights]::FullControl

            $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($userSid, $full, $inherit, $prop, $allow)))
            $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule($systemSid, $full, $inherit, $prop, $allow)))
            Set-Acl -LiteralPath $Path -AclObject $acl
        } catch {
            $null = $_
        }
    } else {
        $mode = if ($IsDirectory.IsPresent) { '0700' } else { '0600' }
        & chmod $mode $Path 2>$null
    }
}

function New-ArcPrivateDirectory {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )
    if (-not (Test-Path -LiteralPath $Path)) {
        New-Item -ItemType Directory -Path $Path -Force | Out-Null
    }
    Set-ArcPrivateAcl -Path $Path -IsDirectory
}

function Write-ArcPrivateUtf8File {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,
        [Parameter(Mandatory = $true)]
        [string]$Content
    )
    $dir = Split-Path -Path $Path -Parent
    if (-not [string]::IsNullOrEmpty($dir)) {
        New-ArcPrivateDirectory -Path $dir
    }
    $tmpPath = Join-Path $dir (".tmp." + [System.Guid]::NewGuid().ToString('N'))
    $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
    try {
        [System.IO.File]::WriteAllText($tmpPath, $Content, $utf8NoBom)
        Set-ArcPrivateAcl -Path $tmpPath
        Move-Item -LiteralPath $tmpPath -Destination $Path -Force
        Set-ArcPrivateAcl -Path $Path
    } catch {
        if (Test-Path -LiteralPath $tmpPath) {
            Remove-Item -LiteralPath $tmpPath -Force -ErrorAction SilentlyContinue
        }
        throw
    }
}

function New-ArcRandomHex {
    param(
        [int]$ByteCount = 24
    )
    $bytes = New-Object 'byte[]' $ByteCount
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    try {
        $rng.GetBytes($bytes)
    } finally {
        $rng.Dispose()
    }
    return ([System.BitConverter]::ToString($bytes).Replace('-', '').ToLowerInvariant())
}

function Get-ArcVardiffForTier {
    [CmdletBinding()]
    param(
        [string]$Tier = 'small',
        [string]$HashSource = 'spot-hash'
    )
    switch ($Tier) {
        'starter' {
            $vd = if ($HashSource -eq 'local-miner') { 512 } else { 4096 }
            return [PSCustomObject]@{ VardiffMin = $vd; MrrPasswordHint = 'x' }
        }
        'small' {
            return [PSCustomObject]@{ VardiffMin = 65536; MrrPasswordHint = 'd=232830 (for ~100 TH/s MRR rigs; or x)' }
        }
        'medium' {
            return [PSCustomObject]@{ VardiffMin = 262144; MrrPasswordHint = 'x (or rig-suggested d=...)' }
        }
        'large' {
            return [PSCustomObject]@{ VardiffMin = 8388608; MrrPasswordHint = 'x' }
        }
        default {
            [Console]::Error.WriteLine("Invalid hash tier: $Tier (expected starter, small, medium, or large)")
            return $null
        }
    }
}

function Test-ArcPoolPubkey {
    [CmdletBinding()]
    param(
        [string]$PoolMode = 'pool',
        [AllowEmptyString()]
        [string]$Pubkey = '',
        [switch]$DryRun
    )
    if ($PoolMode -eq 'solo') {
        return $true
    }
    if ([string]::IsNullOrEmpty($Pubkey) -or $Pubkey.StartsWith('REPLACE_WITH_', [System.StringComparison]::Ordinal)) {
        if ($DryRun.IsPresent) {
            [Console]::Error.WriteLine('Warning: Arc Mining Pool pubkey is still the staging placeholder in config/pools.json.')
            [Console]::Error.WriteLine('Live pooled launch will fail until profiles.arc_primary.pool_pubkey is replaced with the 128-hex ratum-prime public key.')
            return $true
        }
        [Console]::Error.WriteLine('Refusing live pooled launch: Arc Mining Pool pubkey is still the staging placeholder.')
        [Console]::Error.WriteLine('Edit config/pools.json and replace profiles.arc_primary.pool_pubkey with the 128-hex ratum-prime public key, then cut the next installer release.')
        [Console]::Error.WriteLine('Until that release is published, pass --pool-pubkey <128-hex>, switch to --pool-mode solo, or run with --dry-run.')
        return $false
    }
    if ($Pubkey -notmatch '^[0-9a-fA-F]{128}$') {
        [Console]::Error.WriteLine('Invalid datum.pool_pubkey: expected exactly 128 hexadecimal characters.')
        return $false
    }
    return $true
}

function Resolve-ArcCurlPathForBlocknotify {
    $sysRoot = $env:SystemRoot
    if ([string]::IsNullOrEmpty($sysRoot)) { $sysRoot = 'C:\Windows' }
    $sysCurl = $sysRoot.TrimEnd('\', '/') + '\System32\curl.exe'
    $candidate = $sysCurl
    $onWin = ($PSVersionTable.PSEdition -eq 'Desktop') -or
             (($null -ne $IsWindows) -and [bool]$IsWindows) -or
             ([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT)
    if ($onWin -and (-not (Test-Path -LiteralPath $sysCurl -PathType Leaf))) {
        $cmd = Get-Command curl.exe -ErrorAction SilentlyContinue
        if ($cmd -and -not [string]::IsNullOrEmpty($cmd.Source)) {
            $candidate = $cmd.Source
        }
    }
    if ($candidate -match '[\x00-\x1f\x7f]') {
        [Console]::Error.WriteLine('Config error: resolved curl.exe path contains control characters; refusing to write blocknotify.')
        return $null
    }
    return $candidate
}

function Write-ArcBitcoinConf {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$OutputPath,
        [int]$PruneMb = 5500,
        [int]$DbcacheMb = 256,
        [int]$Par = 2,
        [int]$MaxMempoolMb = 150,
        [int]$MaxConnections = 16,
        [int]$BlockMaxWeight = 785000,
        [int]$BlockReservedWeight = 66000,
        [int]$TxIndex = 0,
        [string]$Mode = 'local',
        [string]$KnotsVersion = '29.4.3.knots20260508',
        [string]$TemplatePresetFile = '',
        [string]$TemplatePresetId = 'arc-standard',
        [string]$TemplatePresetName = 'Arc Standard'
    )

    if ($PruneMb -gt 0) {
        $TxIndex = 0
    }
    $listenVal = if ($Mode -eq 'vps' -and $PruneMb -eq 0) { 1 } else { 0 }

    $curlBin = Resolve-ArcCurlPathForBlocknotify
    if ([string]::IsNullOrEmpty($curlBin)) { return $false }

    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add('# Generated by arc-node-installer (https://github.com/buildquietly11/arc-node-installer)')
    $lines.Add("# Node: Bitcoin Knots $KnotsVersion (XBT Blake2b)")
    $lines.Add('# Consensus: RDTS 800,000 weight cap, 25,920-block (~180d) Coinbase Maturity Period from #979,919.')
    $lines.Add('')
    $lines.Add('server=1')
    $lines.Add('daemon=0')
    $lines.Add("listen=$listenVal")
    $lines.Add("prune=$PruneMb")
    $lines.Add("dbcache=$DbcacheMb")
    $lines.Add("par=$Par")
    $lines.Add("maxmempool=$MaxMempoolMb")
    $lines.Add("maxconnections=$MaxConnections")
    if ($PruneMb -eq 0 -and $TxIndex -eq 1) {
        $lines.Add('txindex=1')
    }
    $lines.Add('')
    $lines.Add('# Reserve space for pooled DATUM coinbase outputs under RDTS limit')
    $lines.Add("blockmaxweight=$BlockMaxWeight")
    $lines.Add("blockreservedweight=$BlockReservedWeight")

    if (-not [string]::IsNullOrEmpty($TemplatePresetFile) -and (Get-Command Format-ArcPresetConf -ErrorAction SilentlyContinue)) {
        $presetBlock = Format-ArcPresetConf -Path $TemplatePresetFile -PresetId $TemplatePresetId -PresetName $TemplatePresetName
        if ($null -eq $presetBlock) { return $false }
        $lines.Add($presetBlock)
    }

    $lines.Add('')
    $lines.Add('# Strictly loopback-bound JSON-RPC authenticated via ephemeral .cookie')
    $lines.Add('rpcbind=127.0.0.1')
    $lines.Add('rpcallowip=127.0.0.1')
    $lines.Add('rpcport=8332')
    $lines.Add('')
    $lines.Add('# Instant block notification to local ratum-gateway API')
    $lines.Add("blocknotify=`"$curlBin`" -fsS --max-time 2 http://127.0.0.1:7152/NOTIFY >NUL 2>&1")
    $lines.Add('')

    Write-ArcPrivateUtf8File -Path $OutputPath -Content ($lines -join "`n")
    return $true
}

function Write-ArcGatewayConfig {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$OutputPath,
        [Parameter(Mandatory = $true)]
        [string]$PoolAddress,
        [Parameter(Mandatory = $true)]
        [string]$CookieFile,
        [Parameter(Mandatory = $true)]
        [string]$SubmitBlocksDir,
        [Parameter(Mandatory = $true)]
        [string]$LogFile,
        [string]$StratumListenAddr = '127.0.0.1',
        [int]$StratumListenPort = 23334,
        [int]$VardiffMin = 65536,
        [string]$PoolMode = 'pool',
        [AllowEmptyString()]
        [string]$PoolHost = 'datum.arcxbt.com',
        [int]$PoolPort = 23335,
        [AllowEmptyString()]
        [string]$PoolPubkey = '',
        [AllowEmptyString()]
        [string]$PoolUrl = 'https://pool.arcxbt.com',
        [string]$WorkerName = '',
        [bool]$EnableCharitySplit = $false,
        [AllowEmptyString()]
        [string]$CharityAddress = '',
        [AllowEmptyString()]
        [string]$PreserveAdminHex = '',
        [switch]$DryRun
    )

    if ([string]::IsNullOrEmpty($PoolAddress)) {
        [Console]::Error.WriteLine('Config error: PoolAddress is required to write datum_gateway_config.json')
        return $false
    }

    if (-not (Test-ArcPoolPubkey -PoolMode $PoolMode -Pubkey $PoolPubkey -DryRun:$DryRun)) {
        return $false
    }

    $pooledOnly = 'true'
    if ($PoolMode -eq 'solo') {
        $PoolHost = ''
        $PoolPubkey = ''
        $PoolUrl = ''
        $pooledOnly = 'false'
    }

    $modifiersJson = '{}'
    if ($EnableCharitySplit) {
        if ([string]::IsNullOrEmpty($CharityAddress)) {
            [Console]::Error.WriteLine('Config error: CharityAddress is required when charity split is enabled.')
            return $false
        }
        $escCharity = ConvertTo-ArcJsonString -Value $CharityAddress
        $modifiersJson = "{`n      `"charity`": {`n        `"$escCharity`": 0.005,`n        `"`": 0.995`n      }`n    }"
    }

    $adminPw = ''
    if (-not [string]::IsNullOrEmpty($PreserveAdminHex) -and ($PreserveAdminHex -match '^[0-9a-fA-F]{48}$')) {
        $adminPw = $PreserveAdminHex
    } else {
        $adminPw = New-ArcRandomHex -ByteCount 24
        if ($adminPw -notmatch '^[0-9a-f]{48}$') {
            [Console]::Error.WriteLine('Internal error: generated api.admin_password is not 48 lowercase hex characters.')
            return $false
        }
    }

    $coinbaseSecondary = 'ArcXBT'
    if (-not [string]::IsNullOrEmpty($WorkerName)) {
        $cleanTag = [System.Text.RegularExpressions.Regex]::Replace($WorkerName, '[^A-Za-z0-9._-]', '')
        if ($cleanTag.Length -gt 24) { $cleanTag = $cleanTag.Substring(0, 24) }
        if (-not [string]::IsNullOrEmpty($cleanTag)) {
            $coinbaseSecondary = "ArcXBT/$cleanTag"
        }
    }

    $escCookie = ConvertTo-ArcJsonString -Value $CookieFile
    $escPoolAddr = ConvertTo-ArcJsonString -Value $PoolAddress
    $escSubmitDir = ConvertTo-ArcJsonString -Value $SubmitBlocksDir
    $escPoolHost = ConvertTo-ArcJsonString -Value $PoolHost
    $escPoolPubkey = ConvertTo-ArcJsonString -Value $PoolPubkey
    $escPoolUrl = ConvertTo-ArcJsonString -Value $PoolUrl
    $escStratumAddr = ConvertTo-ArcJsonString -Value $StratumListenAddr
    $escLogFile = ConvertTo-ArcJsonString -Value $LogFile
    $escAdminPw = ConvertTo-ArcJsonString -Value $adminPw
    $escCbSecondary = ConvertTo-ArcJsonString -Value $coinbaseSecondary

    $json = @"
{
  "bitcoind": {
    "rpcurl": "http://127.0.0.1:8332",
    "rpccookiefile": "$escCookie",
    "work_update_seconds": 40,
    "notify_fallback": true
  },
  "stratum": {
    "listen_addr": "$escStratumAddr",
    "listen_port": $StratumListenPort,
    "max_clients": 128,
    "max_clients_per_thread": 64,
    "max_threads": 2,
    "vardiff_min": $VardiffMin,
    "vardiff_target_shares_min": 3,
    "vardiff_quickdiff_count": 8,
    "vardiff_quickdiff_delta": 8,
    "share_stale_seconds": 120,
    "require_address_username": true,
    "username_modifiers": $modifiersJson
  },
  "mining": {
    "pool_address": "$escPoolAddr",
    "coinbase_tag_primary": "",
    "coinbase_tag_secondary": "$escCbSecondary",
    "coinbase_unique_id": 4242,
    "save_submitblocks_dir": "$escSubmitDir"
  },
  "datum": {
    "pool_host": "$escPoolHost",
    "pool_port": $PoolPort,
    "pool_pubkey": "$escPoolPubkey",
    "pool_url": "$escPoolUrl",
    "fallback_pools": [],
    "pool_pass_workers": true,
    "pool_pass_full_users": true,
    "pooled_mining_only": $pooledOnly,
    "protocol_v3": true,
    "protocol_global_timeout": 60
  },
  "api": {
    "listen_addr": "127.0.0.1",
    "listen_port": 7152,
    "miner_listen_addr": "127.0.0.1",
    "miner_listen_port": 8000,
    "admin_password": "$escAdminPw",
    "modify_conf": false
  },
  "logger": {
    "log_to_console": true,
    "log_to_stderr": false,
    "log_to_file": true,
    "log_file": "$escLogFile",
    "log_rotate_daily": true,
    "log_calling_function": true,
    "log_level_console": 2,
    "log_level_file": 2
  }
}
"@
    $json = $json.Replace("`r`n", "`n") + "`n"

    # Validate JSON structure before writing to final path.
    # Note: username_modifiers may legally contain an empty-string key ("": 0.995)
    # per iohzrd/ratum config.rs; PowerShell's PSCustomObject rejects empty property
    # names, so validate with JsonDocument (.NET Core/PS7+) or JavaScriptSerializer (PS 5.1).
    $jsonValid = $false
    try {
        if ($PSVersionTable.PSVersion.Major -ge 7) {
            $doc = [System.Text.Json.JsonDocument]::Parse($json)
            if ($null -ne $doc) {
                $doc.Dispose()
                $jsonValid = $true
            }
        } else {
            Add-Type -AssemblyName System.Web.Extensions -ErrorAction Stop
            $ser = New-Object System.Web.Script.Serialization.JavaScriptSerializer
            $null = $ser.DeserializeObject($json)
            $jsonValid = $true
        }
    } catch {
        $jsonValid = $false
    }
    if (-not $jsonValid) {
        [Console]::Error.WriteLine('Internal error: generated datum_gateway_config.json failed JSON validation.')
        return $false
    }

    Write-ArcPrivateUtf8File -Path $OutputPath -Content $json
    return $true
}

function Format-ArcStateQuote {
    param(
        [AllowEmptyString()]
        [string]$Value = ''
    )
    return ("'" + $Value.Replace("'", "''") + "'")
}

function Write-ArcStateEnv {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$OutputPath,
        [Parameter(Mandatory = $true)]
        [hashtable]$State
    )

    $keys = @(
        'ARC_MODE', 'ARC_CONFIG_DIR', 'ARC_ADDRESS', 'ARC_ADDRESS_TYPE',
        'ARC_WORKER', 'ARC_HASH_SOURCE', 'ARC_HASH_TIER', 'ARC_VARDIFF_MIN',
        'ARC_MRR_PASSWORD_HINT', 'ARC_POOL_MODE', 'ARC_POOL_HOST', 'ARC_POOL_PORT',
        'ARC_POOL_URL', 'ARC_DASHBOARD_URL', 'ARC_ENABLE_CHARITY_SPLIT',
        'ARC_CHARITY_ADDRESS', 'ARC_TUNNEL_MODE', 'ARC_TUNNEL_ENDPOINT',
        'ARC_STRATUM_LISTEN_ADDR', 'ARC_STRATUM_LISTEN_PORT', 'ARC_RUNTIME',
        'ARC_KNOTS_VERSION', 'ARC_RATUM_VERSION', 'ARC_PROFILE_NAME',
        'ARC_PRUNE_MB', 'ARC_NODE_PAIR_CODE', 'ARC_NODE_STATUS_TOKEN',
        'ARC_TELEMETRY_DISABLED', 'ARC_TEMPLATE_PRESET',
        'ARC_TEMPLATE_PRESET_NAME', 'ARC_TEMPLATE_PRESET_FILE'
    )

    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add('# Generated by arc-node-installer (do not store private keys here)')
    foreach ($k in $keys) {
        $v = if ($State.ContainsKey($k) -and $null -ne $State[$k]) { [string]$State[$k] } else { '' }
        $lines.Add("$k=$(Format-ArcStateQuote -Value $v)")
    }
    $lines.Add('')

    Write-ArcPrivateUtf8File -Path $OutputPath -Content ($lines -join "`n")
    return $true
}

function Read-ArcStateEnv {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return $null
    }

    $allowed = @(
        'ARC_MODE', 'ARC_CONFIG_DIR', 'ARC_ADDRESS', 'ARC_ADDRESS_TYPE',
        'ARC_WORKER', 'ARC_HASH_SOURCE', 'ARC_HASH_TIER', 'ARC_VARDIFF_MIN',
        'ARC_MRR_PASSWORD_HINT', 'ARC_POOL_MODE', 'ARC_POOL_HOST', 'ARC_POOL_PORT',
        'ARC_POOL_URL', 'ARC_DASHBOARD_URL', 'ARC_ENABLE_CHARITY_SPLIT',
        'ARC_CHARITY_ADDRESS', 'ARC_TUNNEL_MODE', 'ARC_TUNNEL_ENDPOINT',
        'ARC_STRATUM_LISTEN_ADDR', 'ARC_STRATUM_LISTEN_PORT', 'ARC_RUNTIME',
        'ARC_KNOTS_VERSION', 'ARC_RATUM_VERSION', 'ARC_PROFILE_NAME',
        'ARC_PRUNE_MB', 'ARC_NODE_PAIR_CODE', 'ARC_NODE_STATUS_TOKEN',
        'ARC_TELEMETRY_DISABLED', 'ARC_TEMPLATE_PRESET',
        'ARC_TEMPLATE_PRESET_NAME', 'ARC_TEMPLATE_PRESET_FILE'
    )

    $state = @{}
    $rawLines = [System.IO.File]::ReadAllLines($Path, [System.Text.Encoding]::UTF8)
    foreach ($line in $rawLines) {
        if ([string]::IsNullOrWhiteSpace($line) -or $line.StartsWith('#')) { continue }
        $eqIdx = $line.IndexOf('=')
        if ($eqIdx -lt 1) { continue }
        $key = $line.Substring(0, $eqIdx).Trim()
        if ($allowed -notcontains $key) { continue }
        $val = $line.Substring($eqIdx + 1)
        if ($val.Length -ge 2 -and $val.StartsWith("'") -and $val.EndsWith("'")) {
            $val = $val.Substring(1, $val.Length - 2).Replace("''", "'")
        }
        $state[$key] = $val
    }

    if ([string]::IsNullOrEmpty($state['ARC_MODE'])) { $state['ARC_MODE'] = 'local' }
    if ([string]::IsNullOrEmpty($state['ARC_POOL_MODE'])) { $state['ARC_POOL_MODE'] = 'pool' }
    if ($state['ARC_POOL_MODE'] -eq 'solo') {
        $state['ARC_POOL_HOST'] = ''
    } elseif ([string]::IsNullOrEmpty($state['ARC_POOL_HOST'])) {
        $state['ARC_POOL_HOST'] = 'datum.arcxbt.com'
    }
    if ([string]::IsNullOrEmpty($state['ARC_POOL_PORT'])) { $state['ARC_POOL_PORT'] = '23335' }
    if ([string]::IsNullOrEmpty($state['ARC_DASHBOARD_URL'])) { $state['ARC_DASHBOARD_URL'] = 'https://pool.arcxbt.com' }
    if ([string]::IsNullOrEmpty($state['ARC_STRATUM_LISTEN_ADDR'])) { $state['ARC_STRATUM_LISTEN_ADDR'] = '127.0.0.1' }
    if ([string]::IsNullOrEmpty($state['ARC_STRATUM_LISTEN_PORT'])) { $state['ARC_STRATUM_LISTEN_PORT'] = '23334' }
    if ([string]::IsNullOrEmpty($state['ARC_TUNNEL_MODE'])) { $state['ARC_TUNNEL_MODE'] = 'none' }
    if ($null -eq $state['ARC_TUNNEL_ENDPOINT']) { $state['ARC_TUNNEL_ENDPOINT'] = '' }
    if ([string]::IsNullOrEmpty($state['ARC_ENABLE_CHARITY_SPLIT'])) { $state['ARC_ENABLE_CHARITY_SPLIT'] = 'false' }
    if ([string]::IsNullOrEmpty($state['ARC_MRR_PASSWORD_HINT'])) { $state['ARC_MRR_PASSWORD_HINT'] = 'x' }
    if ($null -eq $state['ARC_NODE_PAIR_CODE']) { $state['ARC_NODE_PAIR_CODE'] = '' }
    if ($null -eq $state['ARC_NODE_STATUS_TOKEN']) { $state['ARC_NODE_STATUS_TOKEN'] = '' }
    if ([string]::IsNullOrEmpty($state['ARC_TELEMETRY_DISABLED'])) { $state['ARC_TELEMETRY_DISABLED'] = 'false' }

    return $state
}

function Get-ArcPoolsJsonObject {
    param(
        [string]$PoolsPath = '',
        [string]$ConfigDir = '',
        [string]$RepoRoot = ''
    )
    $candidates = @()
    if (-not [string]::IsNullOrEmpty($PoolsPath)) { $candidates += $PoolsPath }
    if (-not [string]::IsNullOrEmpty($ConfigDir)) { $candidates += (Join-Path $ConfigDir 'config\pools.json') }
    if (-not [string]::IsNullOrEmpty($RepoRoot)) { $candidates += (Join-Path $RepoRoot 'config\pools.json') }
    if (-not [string]::IsNullOrEmpty($PSScriptRoot)) {
        $candidates += (Join-Path (Split-Path (Split-Path $PSScriptRoot -Parent) -Parent) 'config\pools.json')
    }
    foreach ($cand in $candidates) {
        if (-not [string]::IsNullOrEmpty($cand) -and (Test-Path -LiteralPath $cand -PathType Leaf)) {
            try {
                return ([System.IO.File]::ReadAllText($cand, [System.Text.Encoding]::UTF8) | ConvertFrom-Json)
            } catch {
                return $null
            }
        }
    }
    if (Get-Command Get-ArcEmbeddedPoolsJson -ErrorAction SilentlyContinue) {
        try {
            return ((Get-ArcEmbeddedPoolsJson) | ConvertFrom-Json)
        } catch {
            return $null
        }
    }
    return $null
}

function Get-ArcPoolsPrimaryField {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Field,
        [string]$PoolsPath = '',
        [string]$ConfigDir = '',
        [string]$RepoRoot = ''
    )
    $obj = Get-ArcPoolsJsonObject -PoolsPath $PoolsPath -ConfigDir $ConfigDir -RepoRoot $RepoRoot
    if ($null -eq $obj -or $null -eq $obj.profiles -or $null -eq $obj.profiles.arc_primary) {
        return ''
    }
    $arc = $obj.profiles.arc_primary
    if ($Field -eq 'charity_address') {
        if ($arc.optional_charity_split) { return [string]$arc.optional_charity_split.address }
        return ''
    }
    $prop = $arc.PSObject.Properties[$Field]
    if ($null -ne $prop -and $null -ne $prop.Value) {
        return [string]$prop.Value
    }
    return ''
}

function Get-ArcDatumFeePhrase {
    param(
        [string]$PoolMode = 'pool',
        [string]$PoolsPath = '',
        [string]$ConfigDir = '',
        [string]$RepoRoot = ''
    )
    if ($PoolMode -eq 'solo') {
        return '0.00% pool fee in solo mode'
    }

    $launchDate = Get-ArcPoolsPrimaryField -Field 'launch_date' -PoolsPath $PoolsPath -ConfigDir $ConfigDir -RepoRoot $RepoRoot
    $daysStr = Get-ArcPoolsPrimaryField -Field 'launch_month_days' -PoolsPath $PoolsPath -ConfigDir $ConfigDir -RepoRoot $RepoRoot
    $datumLaunchStr = Get-ArcPoolsPrimaryField -Field 'datum_launch_fee_bps' -PoolsPath $PoolsPath -ConfigDir $ConfigDir -RepoRoot $RepoRoot
    $datumStdStr = Get-ArcPoolsPrimaryField -Field 'datum_standard_fee_bps' -PoolsPath $PoolsPath -ConfigDir $ConfigDir -RepoRoot $RepoRoot
    $stratumLaunchStr = Get-ArcPoolsPrimaryField -Field 'stratum_launch_fee_bps' -PoolsPath $PoolsPath -ConfigDir $ConfigDir -RepoRoot $RepoRoot
    $stratumStdStr = Get-ArcPoolsPrimaryField -Field 'stratum_standard_fee_bps' -PoolsPath $PoolsPath -ConfigDir $ConfigDir -RepoRoot $RepoRoot

    $days = if ($daysStr -match '^\d+$') { [int]$daysStr } else { 30 }
    $dl = if ($datumLaunchStr -match '^\d+$') { [int]$datumLaunchStr } else { 0 }
    $ds = if ($datumStdStr -match '^\d+$') { [int]$datumStdStr } else { 100 }
    $sl = if ($stratumLaunchStr -match '^\d+$') { [int]$stratumLaunchStr } else { 100 }
    $ss = if ($stratumStdStr -match '^\d+$') { [int]$stratumStdStr } else { 150 }

    $todayStr = if (-not [string]::IsNullOrEmpty($env:ARC_TEST_UTC_TODAY)) {
        $env:ARC_TEST_UTC_TODAY
    } else {
        [DateTime]::UtcNow.ToString('yyyy-MM-dd')
    }

    $launchActive = $true
    if (-not [string]::IsNullOrEmpty($launchDate) -and $launchDate -ne 'null') {
        try {
            $startDt = [DateTime]::ParseExact($launchDate, 'yyyy-MM-dd', [System.Globalization.CultureInfo]::InvariantCulture)
            $endStr = $startDt.AddDays($days).ToString('yyyy-MM-dd')
            $launchActive = ([string]::CompareOrdinal($todayStr, $endStr) -lt 0)
        } catch {
            $launchActive = $true
        }
    }

    $dlFmt = '{0}.{1:00}%' -f [int][Math]::Floor($dl / 100), ($dl % 100)
    $dsFmt = '{0}.{1:00}%' -f [int][Math]::Floor($ds / 100), ($ds % 100)
    $slFmt = '{0}.{1:00}%' -f [int][Math]::Floor($sl / 100), ($sl % 100)
    $ssFmt = '{0}.{1:00}%' -f [int][Math]::Floor($ss / 100), ($ss % 100)

    if ($launchActive) {
        if (-not [string]::IsNullOrEmpty($launchDate) -and $launchDate -ne 'null') {
            return "Launch month: $dlFmt DATUM (from $launchDate, $days days) | after launch month $dsFmt DATUM | hosted Stratum $slFmt now, $ssFmt after"
        }
        return "Launch month: $dlFmt DATUM ($days days from LAUNCH_DATE; date not set) | after launch month $dsFmt DATUM | hosted Stratum $slFmt now, $ssFmt after"
    }
    return "$dsFmt DATUM pool fee | hosted Stratum $ssFmt"
}

function Get-ArcFailoverSummary {
    param(
        [string]$PoolMode = 'pool',
        [string]$Worker = ''
    )
    if ($PoolMode -eq 'solo') {
        return ''
    }
    return @(
        '  FAILOVER BACKUP POOL:',
        '    stratum+tcp://stratum.arcxbt.com:23334',
        "    Username: $Worker",
        '    Failover only - skips DATUM, Arc builds the block, billed at the Stratum rate.'
    ) -join "`n"
}
