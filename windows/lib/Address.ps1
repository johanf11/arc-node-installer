# windows/lib/Address.ps1 - Pure Windows PowerShell 5.1 + .NET cryptographic address
# validation (BIP-173 Bech32, BIP-350 Bech32m, Base58Check) and redacted secret rejection.
# Zero external dependencies. Safe to dot-source without side effects.

if ($script:_ArcLibAddressLoaded -eq $true) {
    return
}
$script:_ArcLibAddressLoaded = $true

$script:_ArcBech32Charset = 'qpzry9x8gf2tvdw0s3jn54khce6mua7l'
$script:_ArcBase58Charset = '123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz'

function Get-ArcSha256Hash {
    param(
        [Parameter(Mandatory = $true)]
        [byte[]]$Data
    )
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        return ,$sha.ComputeHash($Data)
    } finally {
        $sha.Dispose()
    }
}

function Test-ArcNotSecret {
    [CmdletBinding()]
    param(
        [AllowEmptyString()]
        [string]$InputValue = ''
    )

    if ([string]::IsNullOrEmpty($InputValue)) {
        return $true
    }

    # Check PEM private key header without ever echoing input.
    if ($InputValue -cmatch 'PRIVATE KEY') {
        [Console]::Error.WriteLine('SECURITY WARNING: Input rejected (detected PEM private key material; input redacted and not logged).')
        return $false
    }

    $tokens = @($InputValue -split '\s+' | Where-Object { -not [string]::IsNullOrEmpty($_) })
    if ($tokens.Count -ge 12) {
        [Console]::Error.WriteLine('SECURITY WARNING: Input rejected (looks like a recovery/seed phrase; input redacted and not logged).')
        return $false
    }

    $kind = ''
    foreach ($trimmed in $tokens) {
        if ($trimmed -cmatch '^(xprv|yprv|zprv|tprv|uprv|vprv|Yprv|Zprv|Uprv|Vprv)[1-9A-HJ-NP-Za-km-z]+$') {
            $kind = 'extended private key'
        } elseif ($trimmed -cmatch '^[5KL9c][1-9A-HJ-NP-Za-km-z]{50,51}$') {
            $kind = 'WIF private key'
        } elseif ($trimmed -cmatch '^6P[1-9A-HJ-NP-Za-km-z]{56}$') {
            $kind = 'encrypted BIP-38 private key'
        } elseif ($trimmed -cmatch '^(0x|0X)?[0-9a-fA-F]{64}$') {
            $kind = 'raw 64-hex private key'
        }
        if (-not [string]::IsNullOrEmpty($kind)) {
            break
        }
    }

    if (-not [string]::IsNullOrEmpty($kind)) {
        [Console]::Error.WriteLine("SECURITY WARNING: Input rejected (detected $kind; input redacted and not logged).")
        return $false
    }

    return $true
}

function Test-ArcBech32Address {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Address
    )

    $len = $Address.Length
    if ($len -lt 9 -or $len -gt 90) {
        [Console]::Error.WriteLine('Invalid Bech32/Bech32m address length (must be 9..90 characters).')
        return $null
    }

    $lower = $Address.ToLowerInvariant()
    $upper = $Address.ToUpperInvariant()
    if (($Address -cne $lower) -and ($Address -cne $upper)) {
        [Console]::Error.WriteLine('Invalid address: Bech32/Bech32m addresses cannot mix upper and lower case.')
        return $null
    }

    if (-not $lower.StartsWith('bc1', [System.StringComparison]::Ordinal)) {
        [Console]::Error.WriteLine('Invalid address: unsupported Bech32 prefix (expected bc1q... or bc1p...).')
        return $null
    }

    $dataPart = $lower.Substring(3)
    $dataLen = $dataPart.Length
    if ($dataLen -lt 6) {
        [Console]::Error.WriteLine('Invalid address: Bech32/Bech32m data part is too short.')
        return $null
    }

    $values = New-Object 'int[]' $dataLen
    for ($i = 0; $i -lt $dataLen; $i++) {
        $idx = $script:_ArcBech32Charset.IndexOf($dataPart[$i])
        if ($idx -lt 0) {
            [Console]::Error.WriteLine('Invalid address: invalid Bech32/Bech32m character.')
            return $null
        }
        $values[$i] = $idx
    }

    # BIP-173 / BIP-350 polymod over expanded HRP "bc" + 5-bit data+checksum.
    [uint32[]]$gen = @(0x3b6a57b2, 0x26508e6d, 0x1ea119fa, 0x3d4233dd, 0x2a1462b3)
    [int[]]$hrpExpanded = @(3, 3, 0, 2, 3)
    [uint32]$chk = 1

    foreach ($v in $hrpExpanded) {
        [uint32]$top = $chk -shr 25
        $chk = (($chk -band 0x1ffffff) -shl 5) -bxor [uint32]$v
        for ($b = 0; $b -lt 5; $b++) {
            if ((($top -shr $b) -band 1) -eq 1) {
                $chk = $chk -bxor $gen[$b]
            }
        }
    }
    foreach ($v in $values) {
        [uint32]$top = $chk -shr 25
        $chk = (($chk -band 0x1ffffff) -shl 5) -bxor [uint32]$v
        for ($b = 0; $b -lt 5; $b++) {
            if ((($top -shr $b) -band 1) -eq 1) {
                $chk = $chk -bxor $gen[$b]
            }
        }
    }

    $witver = $values[0]
    if ($witver -eq 0) {
        if ($chk -ne [uint32]1) {
            [Console]::Error.WriteLine('Invalid address: BIP-173 Bech32 checksum failed for SegWit v0 address.')
            return $null
        }
    } elseif ($witver -eq 1) {
        if ($chk -ne [uint32]0x2bc830a3) {
            [Console]::Error.WriteLine('Invalid address: BIP-350 Bech32m checksum failed for Taproot v1 address.')
            return $null
        }
    } else {
        [Console]::Error.WriteLine("Invalid address: witness version $witver is not supported (only v0 bc1q and v1 bc1p are accepted).")
        return $null
    }

    # convertbits(5 -> 8, pad=false) on payload between witness version and 6-char checksum.
    $payloadEnd = $dataLen - 6
    $acc = 0
    $bits = 0
    $progLen = 0
    for ($i = 1; $i -lt $payloadEnd; $i++) {
        $acc = ($acc -shl 5) -bor $values[$i]
        $bits += 5
        while ($bits -ge 8) {
            $bits -= 8
            $progLen++
            if ($bits -gt 0) {
                $acc = $acc -band ((1 -shl $bits) - 1)
            } else {
                $acc = 0
            }
        }
    }

    if ($bits -ge 5) {
        [Console]::Error.WriteLine('Invalid address: non-minimal Bech32/Bech32m padding.')
        return $null
    }
    if ($bits -gt 0 -and $acc -ne 0) {
        [Console]::Error.WriteLine('Invalid address: non-zero Bech32/Bech32m padding bits.')
        return $null
    }

    if ($witver -eq 0 -and $progLen -eq 20) { return 'p2wpkh' }
    if ($witver -eq 0 -and $progLen -eq 32) { return 'p2wsh' }
    if ($witver -eq 1 -and $progLen -eq 32) { return 'p2tr' }

    [Console]::Error.WriteLine("Invalid address: unsupported witness program length ($progLen bytes for v$witver).")
    return $null
}

function Test-ArcBase58CheckAddress {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Address
    )

    $len = $Address.Length
    if ($len -lt 25 -or $len -gt 35) {
        [Console]::Error.WriteLine('Invalid address: Base58Check address length must be 25..35 characters.')
        return $null
    }

    $leadingOnes = 0
    while ($leadingOnes -lt $len -and $Address[$leadingOnes] -ceq '1') {
        $leadingOnes++
    }

    $out = New-Object 'int[]' 35
    for ($i = 0; $i -lt $len; $i++) {
        $val = $script:_ArcBase58Charset.IndexOf($Address[$i])
        if ($val -lt 0) {
            [Console]::Error.WriteLine('Invalid address: invalid Base58 character.')
            return $null
        }
        $carry = $val
        for ($j = 34; $j -ge 0; $j--) {
            $carry += 58 * $out[$j]
            $out[$j] = $carry -band 255
            $carry = $carry -shr 8
        }
        if ($carry -ne 0) {
            [Console]::Error.WriteLine('Invalid address: Base58Check value overflow.')
            return $null
        }
    }

    $firstNz = 0
    while ($firstNz -lt 35 -and $out[$firstNz] -eq 0) {
        $firstNz++
    }

    $totalLen = $leadingOnes + (35 - $firstNz)
    if ($totalLen -ne 25) {
        [Console]::Error.WriteLine('Invalid address: Base58Check payload must decode to exactly 25 bytes.')
        return $null
    }

    $decoded = New-Object 'byte[]' 25
    $pos = 0
    for ($i = 0; $i -lt $leadingOnes; $i++) {
        $decoded[$pos] = [byte]0
        $pos++
    }
    for ($j = $firstNz; $j -lt 35; $j++) {
        $decoded[$pos] = [byte]$out[$j]
        $pos++
    }

    if ($decoded[0] -ne 0 -and $decoded[0] -ne 5) {
        [Console]::Error.WriteLine('Invalid address: unsupported Base58Check version byte (expected mainnet 1... or 3...).')
        return $null
    }

    $payload = New-Object 'byte[]' 21
    [System.Array]::Copy($decoded, 0, $payload, 0, 21)
    $h1 = Get-ArcSha256Hash -Data $payload
    $h2 = Get-ArcSha256Hash -Data $h1

    for ($k = 0; $k -lt 4; $k++) {
        if ($h2[$k] -ne $decoded[21 + $k]) {
            [Console]::Error.WriteLine('Invalid address: Base58Check checksum failed.')
            return $null
        }
    }

    if ($decoded[0] -eq 0) { return 'p2pkh' }
    return 'p2sh'
}

function Test-ArcAddress {
    [CmdletBinding()]
    param(
        [AllowEmptyString()]
        [string]$Address = '',
        [switch]$AllowLegacyXbtPrefix
    )

    if ([string]::IsNullOrEmpty($Address)) {
        [Console]::Error.WriteLine('Invalid address: address cannot be empty.')
        return $null
    }

    if (-not (Test-ArcNotSecret -InputValue $Address)) {
        return $null
    }

    if ($Address -match '[\s\x00-\x1f\x7f]') {
        [Console]::Error.WriteLine('Invalid address: whitespace or control characters are not allowed.')
        return $null
    }

    $lower = $Address.ToLowerInvariant()
    $upper = $Address.ToUpperInvariant()

    if ($lower.StartsWith('xbt1', [System.StringComparison]::Ordinal)) {
        if (-not $AllowLegacyXbtPrefix.IsPresent) {
            [Console]::Error.WriteLine('Invalid address: legacy xbt1... prefix is rejected on mainnet (Knots 29.4.3+ requires bc1q..., bc1p..., 1..., or 3...).')
            return $null
        }
        if (($Address -cne $lower) -and ($Address -cne $upper)) {
            [Console]::Error.WriteLine('Invalid address: legacy xbt1... mock address cannot mix case.')
            return $null
        }
        if ($lower.Length -le 90 -and ($lower -cmatch '^xbt1[0-9a-z]{20,86}$')) {
            return 'legacy-xbt-mock'
        }
        [Console]::Error.WriteLine('Invalid address: malformed legacy xbt1... mock address.')
        return $null
    }

    if ($lower.StartsWith('tb1', [System.StringComparison]::Ordinal) -or $lower.StartsWith('bcrt1', [System.StringComparison]::Ordinal)) {
        [Console]::Error.WriteLine('Invalid address: testnet/regtest addresses are not accepted for mainnet mining.')
        return $null
    }

    if ($lower.StartsWith('bc1', [System.StringComparison]::Ordinal)) {
        return (Test-ArcBech32Address -Address $Address)
    }

    if ($Address.StartsWith('1', [System.StringComparison]::Ordinal) -or $Address.StartsWith('3', [System.StringComparison]::Ordinal)) {
        return (Test-ArcBase58CheckAddress -Address $Address)
    }

    if ($Address.StartsWith('m', [System.StringComparison]::Ordinal) -or
        $Address.StartsWith('n', [System.StringComparison]::Ordinal) -or
        $Address.StartsWith('2', [System.StringComparison]::Ordinal)) {
        [Console]::Error.WriteLine('Invalid address: testnet/regtest addresses are not accepted for mainnet mining.')
        return $null
    }

    [Console]::Error.WriteLine('Invalid address: expected a mainnet XBT/Bitcoin address (bc1q..., bc1p..., 1..., or 3...).')
    return $null
}

function Format-ArcWorkerName {
    [CmdletBinding()]
    param(
        [AllowEmptyString()]
        [string]$RawName = ''
    )

    $val = $RawName
    if ([string]::IsNullOrEmpty($val)) {
        try {
            $val = [System.Net.Dns]::GetHostName()
        } catch {
            $val = $env:COMPUTERNAME
        }
        if ([string]::IsNullOrEmpty($val)) {
            $val = 'arc-worker'
        }
    }

    # Replace whitespace with '-', strip invalid chars, trim leading/trailing punctuation, cap at 48.
    $cleaned = [System.Text.RegularExpressions.Regex]::Replace($val, '\s+', '-')
    $cleaned = [System.Text.RegularExpressions.Regex]::Replace($cleaned, '[^A-Za-z0-9._-]', '')
    $cleaned = $cleaned.Trim('.', '_', '-')
    if ($cleaned.Length -gt 48) {
        $cleaned = $cleaned.Substring(0, 48)
    }
    $cleaned = $cleaned.TrimEnd('.', '_', '-')

    if ([string]::IsNullOrEmpty($cleaned)) {
        return 'arc-worker'
    }
    return $cleaned
}
