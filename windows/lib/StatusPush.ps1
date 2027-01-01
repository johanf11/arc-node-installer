# windows/lib/StatusPush.ps1 - ADR-009 Paired Vercel Status Heartbeat & ADR-010
# canonical schema_version: 1 zero-secret JSON contract (identical to lib/status_push.sh).
# Compatible with Windows PowerShell 5.1+ and PowerShell 7+. Safe to dot-source.

if ($script:_ArcLibStatusPushLoaded -eq $true) {
    return
}
$script:_ArcLibStatusPushLoaded = $true

$script:ArcDefaultDashboardUrl = 'https://pool.arcxbt.com'
$script:_ArcPairAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'

function New-ArcPairCode {
    [CmdletBinding()]
    param()
    $bytes = New-Object 'byte[]' 4
    $rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
    try {
        $rng.GetBytes($bytes)
    } finally {
        $rng.Dispose()
    }
    $chars = New-Object System.Text.StringBuilder 'ARC-'
    for ($i = 0; $i -lt 4; $i++) {
        # 256 is an exact multiple of 32 -> zero modulo bias.
        $idx = [int]$bytes[$i] % 32
        [void]$chars.Append($script:_ArcPairAlphabet[$idx])
    }
    $code = $chars.ToString()
    if ($code -cnotmatch '^ARC-[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{4}$') {
        [Console]::Error.WriteLine('Error: generated pair code failed format verification.')
        return $null
    }
    return $code
}

function New-ArcStatusToken {
    [CmdletBinding()]
    param()
    $tok = New-ArcRandomHex -ByteCount 24
    if ($tok -cnotmatch '^[0-9a-f]{48}$') {
        [Console]::Error.WriteLine('Error: unable to generate 48-hex status token.')
        return $null
    }
    return $tok
}

function ConvertTo-ArcServiceStateToken {
    param([AllowEmptyString()][string]$Value = '')
    switch ($Value) {
        'running'  { return 'running' }
        'stopped'  { return 'stopped' }
        'disabled' { return 'disabled' }
        'unknown'  { return 'unknown' }
        default    { return 'unknown' }
    }
}

function New-ArcStatusPayload {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$State,
        [hashtable]$Status = @{},
        [switch]$AllowUnpaired
    )

    $telemetryDisabled = ($State['ARC_TELEMETRY_DISABLED'] -eq 'true' -or $State['ARC_TELEMETRY_DISABLED'] -eq '1')
    $pairCode = [string]$State['ARC_NODE_PAIR_CODE']
    $pairCodeJson = 'null'
    $telemetryEnabled = 'true'

    if ($telemetryDisabled) {
        $telemetryEnabled = 'false'
        $pairCodeJson = 'null'
    } elseif ($pairCode -cmatch '^ARC-[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{4}$') {
        $telemetryEnabled = 'true'
        $pairCodeJson = '"' + (ConvertTo-ArcJsonString -Value $pairCode) + '"'
    } elseif ($AllowUnpaired.IsPresent -and [string]::IsNullOrEmpty($pairCode)) {
        $telemetryEnabled = 'false'
        $pairCodeJson = 'null'
    } else {
        [Console]::Error.WriteLine('Status payload error: invalid or missing ARC_NODE_PAIR_CODE.')
        return $null
    }

    $minerAddress = [string]$State['ARC_ADDRESS']
    if ([string]::IsNullOrEmpty($minerAddress)) {
        [Console]::Error.WriteLine('Status payload error: missing public ARC_ADDRESS.')
        return $null
    }

    $addrType = [string]$State['ARC_ADDRESS_TYPE']
    if (@('p2wpkh', 'p2wsh', 'p2tr', 'p2pkh', 'p2sh', 'legacy-xbt', 'unknown') -notcontains $addrType) {
        $addrType = 'unknown'
    }
    $workerName = [string]$State['ARC_WORKER']

    $nodeRunning = if ($Status['node_running'] -eq $true -or $Status['node_running'] -eq 'true') { 'true' } else { 'false' }
    $nodeSynced = if ($Status['node_synced'] -eq $true -or $Status['node_synced'] -eq 'true') { 'true' } else { 'false' }
    $nodeProgress = if (([string]$Status['node_progress_pct']) -match '^[0-9]+(\.[0-9]+)?$') { [string]$Status['node_progress_pct'] } else { '0' }
    $nodeHeight = if (([string]$Status['node_tip_height']) -match '^[0-9]+$') { [string]$Status['node_tip_height'] } else { '0' }
    $nodeTipAgeJson = if (([string]$Status['node_tip_age_sec']) -match '^[0-9]+$') { [string]$Status['node_tip_age_sec'] } else { 'null' }
    $nodeMode = if ($State['ARC_MODE'] -eq 'vps') { 'vps' } else { 'local' }
    $knotsVer = if (-not [string]::IsNullOrEmpty($State['ARC_KNOTS_VERSION'])) { [string]$State['ARC_KNOTS_VERSION'] } else { '29.4.3.knots20260508' }

    $gwRunning = if ($Status['gw_running'] -eq $true -or $Status['gw_running'] -eq 'true') { 'true' } else { 'false' }
    $gwConnected = if ($Status['gw_pool_connected'] -eq $true -or $Status['gw_pool_connected'] -eq 'true') { 'true' } else { 'false' }
    $gwServingTemplates = if ($Status['gw_serving_templates'] -eq $true -or $Status['gw_serving_templates'] -eq 'true') { 'true' } else { 'false' }
    $poolMode = if ($State['ARC_POOL_MODE'] -eq 'solo') { 'solo' } else { 'pool' }

    $poolHost = ''
    if ($poolMode -ne 'solo') {
        $poolHost = if (-not [string]::IsNullOrEmpty([string]$Status['gw_pool_host'])) {
            [string]$Status['gw_pool_host']
        } elseif (-not [string]::IsNullOrEmpty([string]$State['ARC_POOL_HOST'])) {
            [string]$State['ARC_POOL_HOST']
        } else {
            'datum.arcxbt.com'
        }
        if (Test-ArcPrivateOrLocalHost -HostName $poolHost) {
            $poolHost = ''
        }
    }
    $poolPort = if (([string]$State['ARC_POOL_PORT']) -match '^[0-9]+$') { [string]$State['ARC_POOL_PORT'] } else { '23335' }

    $poolUrlJson = 'null'
    if ($poolMode -ne 'solo') {
        $rawUrl = if (-not [string]::IsNullOrEmpty([string]$Status['gw_pool_url'])) {
            [string]$Status['gw_pool_url']
        } else {
            [string]$State['ARC_POOL_URL']
        }
        if (-not [string]::IsNullOrEmpty($rawUrl) -and $rawUrl.Length -le 256 -and
            $rawUrl -cmatch '^https://[A-Za-z0-9.-]+(:[0-9]{1,5})?(/[A-Za-z0-9._~:/?#\[\]@!$&''()*+,;=%-]*)?$') {
            try {
                $uriObj = [System.Uri]$rawUrl
                if (-not [string]::IsNullOrEmpty($uriObj.Host) -and (-not (Test-ArcPrivateOrLocalHost -HostName $uriObj.Host))) {
                    $poolUrlJson = '"' + (ConvertTo-ArcJsonString -Value $rawUrl) + '"'
                }
            } catch {
                $poolUrlJson = 'null'
            }
        }
    }
    $ratumVer = if (-not [string]::IsNullOrEmpty($State['ARC_RATUM_VERSION'])) { [string]$State['ARC_RATUM_VERSION'] } else { '0.1.74' }

    $stratumReady = if ($Status['stratum_ready'] -eq $true -or $Status['stratum_ready'] -eq 'true') { 'true' } else { 'false' }
    $reachability = [string]$Status['stratum_reachability']
    if ([string]::IsNullOrEmpty($reachability)) {
        if ($nodeMode -eq 'vps') { $reachability = 'vps' }
        elseif ($State['ARC_TUNNEL_MODE'] -eq 'auto' -or $State['ARC_TUNNEL_MODE'] -eq 'custom') { $reachability = 'tunnel' }
        elseif ($State['ARC_HASH_SOURCE'] -eq 'lan-asic') { $reachability = 'lan' }
        else { $reachability = 'local' }
    }
    if (@('tunnel', 'vps', 'lan', 'local') -notcontains $reachability) { $reachability = 'local' }

    # Never leak loopback or private LAN IPs in public_host.
    $pubHost = [string]$Status['public_host']
    $pubPort = [string]$Status['public_port']
    if ([string]::IsNullOrEmpty($pubHost) -and $State['ARC_TUNNEL_MODE'] -eq 'custom' -and (-not [string]::IsNullOrEmpty([string]$State['ARC_TUNNEL_ENDPOINT']))) {
        $ep = [string]$State['ARC_TUNNEL_ENDPOINT']
        $cIdx = $ep.LastIndexOf(':')
        if ($cIdx -gt 0) {
            $pubHost = $ep.Substring(0, $cIdx)
            $pubPort = $ep.Substring($cIdx + 1)
        }
    }

    $pubHostJson = 'null'
    $pubPortJson = 'null'
    if ($reachability -eq 'tunnel' -or $reachability -eq 'vps') {
        if (-not [string]::IsNullOrEmpty($pubHost) -and (-not (Test-ArcPrivateOrLocalHost -HostName $pubHost))) {
            $pubHostJson = '"' + (ConvertTo-ArcJsonString -Value $pubHost) + '"'
            $pNum = 0
            if ([int]::TryParse($pubPort, [ref]$pNum) -and $pNum -ge 1 -and $pNum -le 65535) {
                $pubPortJson = [string]$pNum
            }
        }
    }

    $hashTier = [string]$State['ARC_HASH_TIER']
    if (@('starter', 'small', 'medium', 'large') -notcontains $hashTier) { $hashTier = 'small' }
    $pwHint = if (-not [string]::IsNullOrEmpty([string]$State['ARC_MRR_PASSWORD_HINT'])) { [string]$State['ARC_MRR_PASSWORD_HINT'] } else { 'x' }

    $isoRe = '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}(\.[0-9]+)?(Z|[+-][0-9]{2}:[0-9]{2})$'
    $hsAt = [string]$Status['mining_handshake_at']
    $miningHandshakeJson = if ($hsAt -cmatch $isoRe) { '"' + (ConvertTo-ArcJsonString -Value $hsAt) + '"' } else { 'null' }
    $ljAt = [string]$Status['mining_last_job_at']
    $miningLastJobJson = if ($ljAt -cmatch $isoRe) { '"' + (ConvertTo-ArcJsonString -Value $ljAt) + '"' } else { 'null' }
    $miningAccepted = if (([string]$Status['mining_accepted_shares']) -match '^[0-9]+$') { [string]$Status['mining_accepted_shares'] } else { '0' }
    $miningRejected = if (([string]$Status['mining_rejected_shares']) -match '^[0-9]+$') { [string]$Status['mining_rejected_shares'] } else { '0' }
    $miningHashrate = if (([string]$Status['mining_hashrate_ths']) -match '^[0-9]+(\.[0-9]+)?$') { [string]$Status['mining_hashrate_ths'] } else { '0' }
    $miningLastShareAgeJson = if (([string]$Status['mining_last_share_age_sec']) -match '^[0-9]+$') { [string]$Status['mining_last_share_age_sec'] } else { 'null' }

    $svcKnots = if (-not [string]::IsNullOrEmpty([string]$Status['svc_knots'])) {
        ConvertTo-ArcServiceStateToken -Value ([string]$Status['svc_knots'])
    } elseif ($nodeRunning -eq 'true') { 'running' } else { 'stopped' }

    $svcGateway = if (-not [string]::IsNullOrEmpty([string]$Status['svc_gateway'])) {
        ConvertTo-ArcServiceStateToken -Value ([string]$Status['svc_gateway'])
    } elseif ($gwRunning -eq 'true') { 'running' } else { 'stopped' }

    $svcTunnel = if (-not [string]::IsNullOrEmpty([string]$Status['svc_tunnel'])) {
        ConvertTo-ArcServiceStateToken -Value ([string]$Status['svc_tunnel'])
    } elseif ($State['ARC_TUNNEL_MODE'] -eq 'none' -or [string]::IsNullOrEmpty([string]$State['ARC_TUNNEL_MODE'])) { 'disabled' } else { 'stopped' }

    $errJson = 'null'
    $errCode = [string]$Status['error_code']
    if (-not [string]::IsNullOrEmpty($errCode) -and $errCode -ne 'null') {
        if ($errCode -cmatch '^[A-Za-z0-9._-]{1,64}$') {
            $errJson = '"' + (ConvertTo-ArcJsonString -Value $errCode) + '"'
        } else {
            $errJson = '"UNKNOWN_ERROR"'
        }
    }

    $updatedAt = [string]$Status['updated_at']
    if ([string]::IsNullOrEmpty($updatedAt)) {
        $updatedAt = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
    }

    $escAddr = ConvertTo-ArcJsonString -Value $minerAddress
    $escWorker = ConvertTo-ArcJsonString -Value $workerName
    $escKnots = ConvertTo-ArcJsonString -Value $knotsVer
    $escPoolHost = ConvertTo-ArcJsonString -Value $poolHost
    $escRatum = ConvertTo-ArcJsonString -Value $ratumVer
    $escPw = ConvertTo-ArcJsonString -Value $pwHint
    $escUpdated = ConvertTo-ArcJsonString -Value $updatedAt

    $payload = @"
{
  "schema_version": 1,
  "pair_code": $pairCodeJson,
  "telemetry_enabled": $telemetryEnabled,
  "miner_address": "$escAddr",
  "address_type": "$addrType",
  "worker_name": "$escWorker",
  "node": {
    "running": $nodeRunning,
    "synced": $nodeSynced,
    "progress_pct": $nodeProgress,
    "tip_height": $nodeHeight,
    "tip_age_sec": $nodeTipAgeJson,
    "mode": "$nodeMode",
    "knots_version": "$escKnots"
  },
  "gateway": {
    "running": $gwRunning,
    "pool_connected": $gwConnected,
    "serving_templates": $gwServingTemplates,
    "pool_mode": "$poolMode",
    "pool_host": "$escPoolHost",
    "pool_port": $poolPort,
    "pool_url": $poolUrlJson,
    "ratum_version": "$escRatum"
  },
  "stratum": {
    "ready": $stratumReady,
    "reachability": "$reachability",
    "public_host": $pubHostJson,
    "public_port": $pubPortJson,
    "hash_tier": "$hashTier",
    "password_hint": "$escPw"
  },
  "mining": {
    "handshake_at": $miningHandshakeJson,
    "last_job_at": $miningLastJobJson,
    "accepted_shares_total": $miningAccepted,
    "rejected_stale_shares": $miningRejected,
    "hashrate_ths_realtime": $miningHashrate,
    "last_share_age_sec": $miningLastShareAgeJson
  },
  "services": {
    "knots": "$svcKnots",
    "gateway": "$svcGateway",
    "tunnel": "$svcTunnel"
  },
  "error_code": $errJson,
  "updated_at": "$escUpdated"
}
"@
    return ($payload.Replace("`r`n", "`n"))
}

function Send-ArcNodeStatus {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [hashtable]$State,
        [hashtable]$Status = @{},
        [string]$DashboardUrl = '',
        [string]$PrebuiltPayload = '',
        [switch]$DryRun
    )

    if ($State['ARC_TELEMETRY_DISABLED'] -eq 'true' -or $State['ARC_TELEMETRY_DISABLED'] -eq '1') {
        return $true
    }
    if ($DryRun.IsPresent) {
        return $true
    }

    $token = [string]$State['ARC_NODE_STATUS_TOKEN']
    if ($token -notmatch '^[0-9a-fA-F]{48}$') {
        return $true
    }

    if ([string]::IsNullOrEmpty($DashboardUrl)) {
        $DashboardUrl = if (-not [string]::IsNullOrEmpty([string]$State['ARC_DASHBOARD_URL'])) {
            [string]$State['ARC_DASHBOARD_URL']
        } else {
            $script:ArcDefaultDashboardUrl
        }
    }
    $DashboardUrl = $DashboardUrl.TrimEnd('/')
    if (-not $DashboardUrl.StartsWith('https://', [System.StringComparison]::OrdinalIgnoreCase)) {
        [Console]::Error.WriteLine('Notice: skipping paired status heartbeat (dashboard URL must use https://).')
        return $true
    }

    $payload = $PrebuiltPayload
    if ([string]::IsNullOrEmpty($payload)) {
        $payload = New-ArcStatusPayload -State $State -Status $Status
        if ([string]::IsNullOrEmpty($payload)) { return $true }
    }

    if (-not [string]::IsNullOrEmpty($env:ARC_TEST_STATUS_SINK)) {
        $utf8NoBom = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllText($env:ARC_TEST_STATUS_SINK, $payload, $utf8NoBom)
        return $true
    }

    try {
        if (Get-Command Set-ArcTls12Protocol -ErrorAction SilentlyContinue) { Set-ArcTls12Protocol }
        $headers = @{
            'Authorization' = "Bearer $token"
            'Content-Type'  = 'application/json'
        }
        $null = Invoke-RestMethod -Uri "$DashboardUrl/api/node-status" -Method Post -Headers $headers -Body $payload -TimeoutSec 5 -UseBasicParsing -ErrorAction Stop
    } catch {
        if ($env:ARC_STATUS_PUSH_VERBOSE -eq 'true') {
            [Console]::Error.WriteLine('Notice: paired status heartbeat skipped (offline or dashboard unavailable).')
        }
    }
    return $true
}

function Open-ArcDashboardUrl {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$PairCode,
        [string]$DashboardUrl = 'https://pool.arcxbt.com',
        [switch]$ForceOpen,
        [switch]$DryRun,
        [switch]$NoBrowser,
        [switch]$NonInteractive,
        [bool]$Interactive = $false
    )

    if ($PairCode -cnotmatch '^ARC-[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{4}$') {
        [Console]::Error.WriteLine('Error: invalid pairing code for dashboard URL.')
        return $false
    }
    $DashboardUrl = $DashboardUrl.TrimEnd('/')
    if ($DashboardUrl -cnotmatch '^https://[^\s\x00-\x1f\x7f]+$') {
        [Console]::Error.WriteLine('Error: dashboard URL must be a valid https:// URL.')
        return $false
    }

    $url = "$DashboardUrl/my-node?code=$PairCode"
    Write-Output $url

    if ($DryRun.IsPresent -or $NoBrowser.IsPresent) {
        return $true
    }
    if (-not $ForceOpen.IsPresent) {
        if ($NonInteractive.IsPresent -or (-not $Interactive)) {
            return $true
        }
    }

    if (-not [string]::IsNullOrEmpty($env:ARC_TEST_BROWSER_SINK)) {
        [System.IO.File]::WriteAllText($env:ARC_TEST_BROWSER_SINK, $url, (New-Object System.Text.UTF8Encoding($false)))
        return $true
    }

    try {
        Start-Process -FilePath $url | Out-Null
    } catch {
        $null = $_
    }
    return $true
}
