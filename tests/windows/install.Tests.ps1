# tests/windows/install.Tests.ps1 — Pester 5+ unit & integration test suite for
# native Windows PowerShell 5.1+ installer and arc-node CLI.
# Runs on both GitHub Actions windows-latest and Linux pwsh.

BeforeAll {
    $script:RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
    . (Join-Path $script:RepoRoot 'windows\lib\Address.ps1')
    . (Join-Path $script:RepoRoot 'windows\lib\Hardware.ps1')
    . (Join-Path $script:RepoRoot 'windows\lib\Checksums.ps1')
    . (Join-Path $script:RepoRoot 'windows\lib\Presets.ps1')
    . (Join-Path $script:RepoRoot 'windows\lib\ConfigGen.ps1')
    . (Join-Path $script:RepoRoot 'windows\lib\Tunnel.ps1')
    . (Join-Path $script:RepoRoot 'windows\lib\StatusPush.ps1')
    . (Join-Path $script:RepoRoot 'windows\lib\Service.ps1')

    $script:ValidP2wpkh = 'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4'
    $script:ValidP2wsh = 'bc1qrp33g0q5c5txsp9arysrx4k6zdkfs4nce4xj0gdcccefvpysxf3qccfmv3'
    $script:ValidP2tr = 'bc1p5cyxnuxmeuwuvkwfem96lqzszd02n6xdcjrs20cac6yqjjwudpxqkedrcr'
    $script:ValidP2pkh = '1A1zP1eP5QGefi2DMPTfTL5SLmv7DivfNa'
    $script:ValidP2sh = '3J98t1WpEZ73CNmQviecrnyiWrnqRhWNLy'
    $script:ValidPubkey = ('b' * 128)
}

Describe 'windows/lib/Address.ps1' {
    It 'accepts valid BIP-173 P2WPKH (lower and upper), P2WSH, BIP-350 P2TR, Base58Check P2PKH and P2SH' {
        Test-ArcAddress -Address $script:ValidP2wpkh | Should -Be 'p2wpkh'
        Test-ArcAddress -Address ($script:ValidP2wpkh.ToUpperInvariant()) | Should -Be 'p2wpkh'
        Test-ArcAddress -Address $script:ValidP2wsh | Should -Be 'p2wsh'
        Test-ArcAddress -Address $script:ValidP2tr | Should -Be 'p2tr'
        Test-ArcAddress -Address 'bc1p0xlxvlhemja6c4dqv22uapctqupfhlxm9h8z3k2e72q4k9hcz7vqzk5jj0' | Should -Be 'p2tr'
        Test-ArcAddress -Address $script:ValidP2pkh | Should -Be 'p2pkh'
        Test-ArcAddress -Address $script:ValidP2sh | Should -Be 'p2sh'
    }

    It 'rejects invalid checksums, mixed case, Bech32-on-v1, witness v2, P2A, and testnet addresses' {
        Test-ArcAddress -Address 'bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t5' | Should -BeNullOrEmpty
        Test-ArcAddress -Address 'Bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4' | Should -BeNullOrEmpty
        Test-ArcAddress -Address 'bc1p0xlxvlhemja6c4dqv22uapctqupfhlxm9h8z3k2e72q4k9hcz7vqh2y7hd' | Should -BeNullOrEmpty
        Test-ArcAddress -Address 'bc1zw508d6qejxtdg4y5r3zarvaryvaxxpcs' | Should -BeNullOrEmpty
        Test-ArcAddress -Address 'bc1pfeessrawgf' | Should -BeNullOrEmpty
        Test-ArcAddress -Address '1A1zP1eP5QGefi2DMPTfTL5SLmv7DivfNb' | Should -BeNullOrEmpty
        Test-ArcAddress -Address 'tb1qw508d6qejxtdg4y5r3zarvary0c5xw7kxpjzsx' | Should -BeNullOrEmpty
        Test-ArcAddress -Address 'mipcBbFg9gMiCh81Kj8tqqdgoZub1ZJRfn' | Should -BeNullOrEmpty
        Test-ArcAddress -Address '2MzQwSSnBHWHqSAqtTVQ6v47XtaisrJa1Vc' | Should -BeNullOrEmpty
    }

    It 'rejects xbt1... by default and allows with -AllowLegacyXbtPrefix' {
        $legacy = 'xbt1qw508d6qejxtdg4y5r3zarvary0c5xw7k9a1b2c'
        Test-ArcAddress -Address $legacy | Should -BeNullOrEmpty
        Test-ArcAddress -Address $legacy -AllowLegacyXbtPrefix | Should -Be 'legacy-xbt-mock'
    }

    It 'rejects WIF, xprv/zprv/tprv, 64-hex, PEM, and 12/24-word seed phrases WITHOUT echoing the secret' {
        $secrets = @(
            ('5' + ('H' * 50)),
            ('K' + ('y' * 51)),
            ('xprv' + ('a' * 60)),
            ('zprv' + ('b' * 60)),
            ('tprv' + ('c' * 60)),
            ('deadbeef' * 8),
            'alpha bravo charlie delta echo foxtrot golf hotel india juliet kilo lima',
            '-----BEGIN PRIVATE KEY----- abc -----END PRIVATE KEY-----'
        )
        foreach ($secret in $secrets) {
            $errWriter = New-Object System.IO.StringWriter
            $origErr = [Console]::Error
            [Console]::SetError($errWriter)
            try {
                $res = Test-ArcAddress -Address $secret
            } finally {
                [Console]::SetError($origErr)
            }
            $res | Should -BeNullOrEmpty
            $errWriter.ToString() | Should -Not -Match ([Regex]::Escape($secret))
        }
    }

    It 'sanitizes worker names cleanly and caps length at 48' {
        Format-ArcWorkerName -RawName '  ..My Win10 PC!@# Rig..  ' | Should -Be 'My-Win10-PC-Rig'
        (Format-ArcWorkerName -RawName ('w' * 70)).Length | Should -Be 48
    }
}

Describe 'windows/lib/Hardware.ps1' {
    AfterEach {
        Remove-Item Env:ARC_TEST_RAM_MB, Env:ARC_TEST_CORES, Env:ARC_TEST_DISK_FREE_GB, Env:ARC_TEST_HAS_BATTERY, Env:ARC_TEST_VCRUNTIME_PRESENT -ErrorAction SilentlyContinue
    }

    It 'selects Low-RAM Compact profile on 4 GB budget Windows PCs' {
        $env:ARC_TEST_RAM_MB = '4096'
        $env:ARC_TEST_CORES = '2'
        $env:ARC_TEST_DISK_FREE_GB = '30'
        $env:ARC_TEST_HAS_BATTERY = 'true'

        $plat = Get-ArcPlatformInfo
        $prof = Select-ArcHardwareProfile -Platform $plat -Mode 'local'
        $prof.ProfileName | Should -Match 'Low-RAM'
        $prof.DbcacheMb | Should -Be 128
        $prof.Par | Should -Be 1
        $prof.MaxMempoolMb | Should -Be 50
        $prof.MaxConnections | Should -Be 12
        $prof.PruneMb | Should -Be 5500
        $prof.TxIndex | Should -Be 0
        $prof.BlockMaxWeight | Should -Be 785000
        $prof.BlockReservedWeight | Should -Be 66000
    }

    It 'selects Desktop / Home Server profile for >=16 GB AC desktop with >=25 GB free' {
        $env:ARC_TEST_RAM_MB = '16384'
        $env:ARC_TEST_DISK_FREE_GB = '100'
        $env:ARC_TEST_HAS_BATTERY = 'false'

        $plat = Get-ArcPlatformInfo
        $prof = Select-ArcHardwareProfile -Platform $plat -Mode 'local'
        $prof.PruneMb | Should -Be 10000
        $prof.DbcacheMb | Should -Be 1024
        $prof.Par | Should -Be 4
        $prof.TxIndex | Should -Be 0
    }

    It 'never emits txindex=1 when prune > 0 and rejects prune 1..549' {
        $env:ARC_TEST_RAM_MB = '16384'
        $env:ARC_TEST_DISK_FREE_GB = '100'
        $plat = Get-ArcPlatformInfo
        (Select-ArcHardwareProfile -Platform $plat -Mode 'local' -OverridePruneMb '200') | Should -BeNullOrEmpty
        $vpsFull = Select-ArcHardwareProfile -Platform $plat -Mode 'vps' -OverridePruneMb '0'
        $vpsFull.TxIndex | Should -Be 1
        $vpsPruned = Select-ArcHardwareProfile -Platform $plat -Mode 'vps' -OverridePruneMb '2000'
        $vpsPruned.TxIndex | Should -Be 0
    }

    It 'detects missing VCRUNTIME140.dll and warns cleanly in preflight' {
        $env:ARC_TEST_RAM_MB = '8192'
        $env:ARC_TEST_DISK_FREE_GB = '40'
        $env:ARC_TEST_VCRUNTIME_PRESENT = 'false'

        Test-ArcVcRuntime | Should -Be $false
        $plat = Get-ArcPlatformInfo
        $prof = Select-ArcHardwareProfile -Platform $plat -Mode 'local'
        $errWriter = New-Object System.IO.StringWriter
        $origErr = [Console]::Error
        [Console]::SetError($errWriter)
        try {
            $ok = Test-ArcPreflight -Platform $plat -Profile $prof
        } finally {
            [Console]::SetError($origErr)
        }
        $ok | Should -Be $true
        $errWriter.ToString() | Should -Match 'vcruntime140\.dll'
    }
}

Describe 'windows/lib/Checksums.ps1' {
    BeforeEach {
        $script:TmpDir = Join-Path ([System.IO.Path]::GetTempPath()) ("arc-pester-chk-" + [Guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $script:TmpDir -Force | Out-Null
    }
    AfterEach {
        Remove-Item Env:ARC_ALLOW_FILE_URL, Env:ARC_SKIP_BINARY_SMOKE -ErrorAction SilentlyContinue
        if (Test-Path -LiteralPath $script:TmpDir) { Remove-Item -LiteralPath $script:TmpDir -Recurse -Force }
    }

    It 'returns exact pinned win64 SHA-256 assets for Knots and ratum-gateway' {
        $k = Get-ArcKnotsAsset -Os 'windows' -Arch 'x86_64'
        $k.Filename | Should -Be 'bitcoin-29.4.3.knots20260508-win64-pgpverifiable.zip'
        $k.Sha256 | Should -Be '3035ee70d108f6ff7fa76b99df9e261181da34a471b30946cf5a1e5e504ec709'

        $r = Get-ArcRatumAsset -Os 'windows' -Arch 'x86_64'
        $r.Filename | Should -Be 'ratum-gateway-0.1.74-x86_64-windows.zip'
        $r.Sha256 | Should -Be '778298af64a7f3a3c293079cbbe2db06255ef86f5be484dc88d4fc635e25fb10'
    }

    It 'verifies SHA-256 before extract and rejects tampered archives' {
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $srcDir = Join-Path $script:TmpDir 'src'
        New-Item -ItemType Directory -Path (Join-Path $srcDir 'bin') -Force | Out-Null
        [System.IO.File]::WriteAllText((Join-Path $srcDir 'bin\ratum-gateway.exe'), 'mock-binary')
        $zipPath = Join-Path $script:TmpDir 'mock-ratum.zip'
        [System.IO.Compression.ZipFile]::CreateFromDirectory($srcDir, $zipPath)
        $goodSha = Get-ArcFileSha256 -Path $zipPath
        $badSha = ('0' * 64)

        $env:ARC_ALLOW_FILE_URL = '1'
        $env:ARC_SKIP_BINARY_SMOKE = '1'
        $fileUri = (New-Object System.UriBuilder -ArgumentList 'file', '', -1, $zipPath).Uri.AbsoluteUri

        $badDest = Join-Path $script:TmpDir 'bad-dest'
        (Invoke-ArcDownloadAndVerify -Url $fileUri -Filename 'mock-ratum.zip' -ExpectedSha256 $badSha -DestDir $badDest -WantedBinaries @('ratum-gateway.exe')) | Should -Be $false
        Test-Path (Join-Path $badDest 'ratum-gateway.exe') | Should -Be $false

        $goodDest = Join-Path $script:TmpDir 'good-dest'
        (Invoke-ArcDownloadAndVerify -Url $fileUri -Filename 'mock-ratum.zip' -ExpectedSha256 $goodSha -DestDir $goodDest -WantedBinaries @('ratum-gateway.exe')) | Should -Be $true
        Test-Path (Join-Path $goodDest 'ratum-gateway.exe') | Should -Be $true
    }

    It 'rejects Zip-Slip path traversal entries before extraction' {
        Add-Type -AssemblyName System.IO.Compression
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $slipZip = Join-Path $script:TmpDir 'slip.zip'
        $fs = [System.IO.File]::Open($slipZip, [System.IO.FileMode]::Create)
        $archive = New-Object System.IO.Compression.ZipArchive($fs, [System.IO.Compression.ZipArchiveMode]::Create, $false)
        try {
            $entry = $archive.CreateEntry('../../evil.exe')
            $sw = New-Object System.IO.StreamWriter($entry.Open())
            $sw.Write('nope')
            $sw.Dispose()
        } finally {
            $archive.Dispose()
            $fs.Dispose()
        }
        $slipSha = Get-ArcFileSha256 -Path $slipZip
        $env:ARC_ALLOW_FILE_URL = '1'
        $env:ARC_SKIP_BINARY_SMOKE = '1'
        $dest = Join-Path $script:TmpDir 'slip-dest'
        $slipUri = (New-Object System.UriBuilder -ArgumentList 'file', '', -1, $slipZip).Uri.AbsoluteUri
        $ok = Invoke-ArcDownloadAndVerify -Url $slipUri -Filename 'slip.zip' -ExpectedSha256 $slipSha -DestDir $dest -WantedBinaries @('evil.exe')
        $ok | Should -Be $false
    }
}

Describe 'windows/lib/Presets.ps1 & windows/lib/ConfigGen.ps1' {
    BeforeEach {
        $script:TmpDir = Join-Path ([System.IO.Path]::GetTempPath()) ("arc-pester-cfg-" + [Guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $script:TmpDir -Force | Out-Null
    }
    AfterEach {
        Remove-Item Env:ARC_TEST_UTC_TODAY -ErrorAction SilentlyContinue
        if (Test-Path -LiteralPath $script:TmpDir) { Remove-Item -LiteralPath $script:TmpDir -Recurse -Force }
    }

    It 'validates all four bundled template presets and rejects invalid ones' {
        foreach ($id in @('arc-standard', 'core-default', 'knots-filtered', 'max-fees')) {
            $p = Resolve-ArcPreset -PresetId $id -RepoRoot $script:RepoRoot
            $p | Should -Not -BeNullOrEmpty
            $p.Id | Should -Be $id
        }
        (Resolve-ArcPreset -PresetId 'not-a-preset' -RepoRoot $script:RepoRoot) | Should -BeNullOrEmpty
    }

    It 'writes UTF-8 without BOM bitcoin.conf and datum_gateway_config.json matching all invariants' {
        $preset = Resolve-ArcPreset -PresetId 'arc-standard' -RepoRoot $script:RepoRoot
        $bConf = Join-Path $script:TmpDir 'knots\bitcoin.conf'
        $gwJson = Join-Path $script:TmpDir 'config\datum_gateway_config.json'
        $stateEnv = Join-Path $script:TmpDir 'config\state.env'

        $okConf = Write-ArcBitcoinConf -OutputPath $bConf -PruneMb 5500 -DbcacheMb 128 -Par 1 -MaxMempoolMb 50 -MaxConnections 12 -TemplatePresetFile $preset.File -TemplatePresetId $preset.Id -TemplatePresetName $preset.Name
        $okConf | Should -Be $true

        # Verify zero UTF-8 BOM (EF BB BF).
        $bBytes = [System.IO.File]::ReadAllBytes($bConf)
        ($bBytes[0] -eq 0xEF -and $bBytes[1] -eq 0xBB -and $bBytes[2] -eq 0xBF) | Should -Be $false

        $bText = [System.IO.File]::ReadAllText($bConf)
        $bText | Should -Match 'blockmaxweight=785000'
        $bText | Should -Match 'blockreservedweight=66000'
        $bText | Should -Match 'rpcbind=127\.0\.0\.1'
        $bText | Should -Match 'rpcallowip=127\.0\.0\.1'
        $bText | Should -Match 'rpcport=8332'
        $bText | Should -Match 'prune=5500'
        $bText | Should -Not -Match 'txindex=1'
        $bText | Should -Match '>NUL 2>&1'

        $okGw = Write-ArcGatewayConfig `
            -OutputPath $gwJson `
            -PoolAddress $script:ValidP2wpkh `
            -CookieFile 'C:\Users\miner\AppData\Local\ArcXBT\knots\.cookie' `
            -SubmitBlocksDir 'C:\Users\miner\AppData\Local\ArcXBT\logs\submitted_blocks' `
            -LogFile 'C:\Users\miner\AppData\Local\ArcXBT\logs\ratum-gateway.log' `
            -PoolMode 'pool' `
            -PoolHost 'datum.arcxbt.com' `
            -PoolPort 23335 `
            -PoolPubkey $script:ValidPubkey `
            -WorkerName 'haiti-pc' `
            -EnableCharitySplit $false
        $okGw | Should -Be $true

        $gwBytes = [System.IO.File]::ReadAllBytes($gwJson)
        ($gwBytes[0] -eq 0xEF -and $gwBytes[1] -eq 0xBB -and $gwBytes[2] -eq 0xBF) | Should -Be $false

        $gwObj = ([System.IO.File]::ReadAllText($gwJson)) | ConvertFrom-Json
        $gwObj.bitcoind.rpcurl | Should -Be 'http://127.0.0.1:8332'
        $gwObj.bitcoind.rpccookiefile | Should -Be 'C:\Users\miner\AppData\Local\ArcXBT\knots\.cookie'
        $gwObj.stratum.require_address_username | Should -Be $true
        $gwObj.api.listen_addr | Should -Be '127.0.0.1'
        $gwObj.api.listen_port | Should -Be 7152
        $gwObj.api.miner_listen_addr | Should -Be '127.0.0.1'
        $gwObj.api.miner_listen_port | Should -Be 8000
        $gwObj.api.admin_password | Should -Match '^[0-9a-f]{48}$'
        $gwObj.datum.protocol_v3 | Should -Be $true

        $gwCharity = Join-Path $script:TmpDir 'datum_gateway_charity.json'
        $okCharity = Write-ArcGatewayConfig `
            -OutputPath $gwCharity `
            -PoolAddress $script:ValidP2wpkh `
            -CookieFile 'C:\Users\miner\AppData\Local\ArcXBT\knots\.cookie' `
            -SubmitBlocksDir 'C:\Users\miner\AppData\Local\ArcXBT\logs\submitted_blocks' `
            -LogFile 'C:\Users\miner\AppData\Local\ArcXBT\logs\ratum-gateway.log' `
            -PoolMode 'pool' `
            -PoolHost 'datum.arcxbt.com' `
            -PoolPort 23335 `
            -PoolPubkey $script:ValidPubkey `
            -WorkerName 'haiti-pc' `
            -EnableCharitySplit $true `
            -CharityAddress $script:ValidP2tr
        $okCharity | Should -Be $true
        $charityRaw = [System.IO.File]::ReadAllText($gwCharity)
        $charityRaw | Should -Match '"charity"'
        $charityRaw | Should -Match '0\.005'
        $charityRaw | Should -Match '"": 0\.995'

        $st = @{
            ARC_MODE = 'local'
            ARC_ADDRESS = $script:ValidP2wpkh
            ARC_WORKER = "o'connor-pc"
            ARC_POOL_MODE = 'pool'
            ARC_POOL_HOST = 'datum.arcxbt.com'
            ARC_POOL_PORT = '23335'
        }
        Write-ArcStateEnv -OutputPath $stateEnv -State $st | Should -Be $true
        $loaded = Read-ArcStateEnv -Path $stateEnv
        $loaded['ARC_WORKER'] | Should -Be "o'connor-pc"
        $loaded['ARC_ADDRESS'] | Should -Be $script:ValidP2wpkh
    }

    It 'enforces pool pubkey placeholder guard and launch-month fee schedule' {
        Test-ArcPoolPubkey -PoolMode 'pool' -Pubkey $script:ArcPlaceholderPoolPubkey | Should -Be $false
        Test-ArcPoolPubkey -PoolMode 'pool' -Pubkey $script:ArcPlaceholderPoolPubkey -DryRun | Should -Be $true
        Test-ArcPoolPubkey -PoolMode 'solo' -Pubkey $script:ArcPlaceholderPoolPubkey | Should -Be $true

        $env:ARC_TEST_UTC_TODAY = '2027-01-15'
        (Get-ArcDatumFeePhrase -PoolMode 'pool' -RepoRoot $script:RepoRoot) | Should -Match '0\.00% DATUM'
        $env:ARC_TEST_UTC_TODAY = '2027-02-05'
        (Get-ArcDatumFeePhrase -PoolMode 'pool' -RepoRoot $script:RepoRoot) | Should -Match '1\.00% DATUM'
    }
}

Describe 'windows/lib/StatusPush.ps1 & windows/lib/Tunnel.ps1 & windows/lib/Service.ps1' {
    BeforeEach {
        $script:TmpDir = Join-Path ([System.IO.Path]::GetTempPath()) ("arc-pester-sp-" + [Guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $script:TmpDir -Force | Out-Null
    }
    AfterEach {
        Remove-Item Env:ARC_TEST_STATUS_SINK, Env:ARC_SERVICE_NO_ACTIVATE, Env:ARC_TEST_TASKS_DIR -ErrorAction SilentlyContinue
        if (Test-Path -LiteralPath $script:TmpDir) { Remove-Item -LiteralPath $script:TmpDir -Recurse -Force }
    }

    It 'generates valid ARC-XXXX pair codes, 48-hex tokens, and zero-secret ADR-010 JSON' {
        $code = New-ArcPairCode
        $tok = New-ArcStatusToken
        $code | Should -Match '^ARC-[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{4}$'
        $tok | Should -Match '^[0-9a-f]{48}$'

        $state = @{
            ARC_MODE = 'local'
            ARC_ADDRESS = $script:ValidP2wpkh
            ARC_ADDRESS_TYPE = 'p2wpkh'
            ARC_WORKER = 'win10-node'
            ARC_HASH_SOURCE = 'spot-hash'
            ARC_HASH_TIER = 'small'
            ARC_POOL_MODE = 'pool'
            ARC_POOL_HOST = 'datum.arcxbt.com'
            ARC_POOL_PORT = '23335'
            ARC_TUNNEL_MODE = 'custom'
            ARC_TUNNEL_ENDPOINT = '192.168.1.50:23334'
            ARC_NODE_PAIR_CODE = $code
            ARC_NODE_STATUS_TOKEN = $tok
            ARC_TELEMETRY_DISABLED = 'false'
        }
        $json = New-ArcStatusPayload -State $state -Status @{ node_running = $true; gw_running = $true }
        $obj = $json | ConvertFrom-Json
        $obj.schema_version | Should -Be 1
        $obj.pair_code | Should -Be $code
        $obj.telemetry_enabled | Should -Be $true
        # Private LAN IP must NEVER leak in public_host
        $obj.stratum.public_host | Should -BeNullOrEmpty
        $json | Should -Not -Match $tok
        $json | Should -Not -Match 'admin_password'
        $json | Should -Not -Match '\.cookie'

        # --no-telemetry sets pair_code=null, telemetry_enabled=false, and sends zero requests
        $state['ARC_TELEMETRY_DISABLED'] = 'true'
        $offJson = New-ArcStatusPayload -State $state -AllowUnpaired
        $offObj = $offJson | ConvertFrom-Json
        $offObj.pair_code | Should -BeNullOrEmpty
        $offObj.telemetry_enabled | Should -Be $false

        $sink = Join-Path $script:TmpDir 'push.json'
        $env:ARC_TEST_STATUS_SINK = $sink
        Send-ArcNodeStatus -State $state | Should -Be $true
        Test-Path $sink | Should -Be $false
    }

    It 'rejects private hosts in external TCP probe' {
        Test-ArcPrivateOrLocalHost -HostName '192.168.1.10' | Should -Be $true
        Test-ArcPrivateOrLocalHost -HostName '100.64.1.5' | Should -Be $true
        Test-ArcPrivateOrLocalHost -HostName '127.0.0.1' | Should -Be $true
        Test-ArcPrivateOrLocalHost -HostName '0.tcp.ngrok.io' | Should -Be $false
        Test-ArcTcpExternal -HostName '192.168.1.10' -Port 23334 | Should -Be $false
    }

    It 'writes per-user Task Scheduler specs with PT0S ExecutionTimeLimit and battery resilience' {
        $env:ARC_SERVICE_NO_ACTIVATE = '1'
        $tasksDir = Join-Path $script:TmpDir 'tasks'
        $env:ARC_TEST_TASKS_DIR = $tasksDir

        Install-ArcService -Mode 'local' -ConfigDir $script:TmpDir -EnableTunnel $false -TelemetryDisabled $false | Should -Be $true
        Test-Path (Join-Path $script:TmpDir 'lib\run-service.ps1') | Should -Be $true
        $knotsSpec = ([System.IO.File]::ReadAllText((Join-Path $tasksDir 'Knots.json'))) | ConvertFrom-Json
        $knotsSpec.run_level | Should -Be 'Limited'
        $knotsSpec.execution_time_limit | Should -Be 'PT0S'
        $knotsSpec.allow_start_if_on_batteries | Should -Be $true
        $knotsSpec.dont_stop_on_batteries | Should -Be $true
        $knotsSpec.low_priority_knots | Should -Be $true
        Test-Path (Join-Path $tasksDir 'RatumGateway.json') | Should -Be $true
        Test-Path (Join-Path $tasksDir 'Watch.json') | Should -Be $true
    }
}
