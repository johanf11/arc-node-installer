# windows/lib/Checksums.ps1 - Pinned upstream Windows x86_64 binary manifest,
# resumable HTTPS downloads, SHA-256 verification before extract, Zip-Slip protection,
# Mark-of-the-Web Unblock-File, and --version smoke testing (including VCRUNTIME140.dll
# and Windows Defender quarantine detection).
# Compatible with Windows PowerShell 5.1+ and PowerShell 7+. Safe to dot-source.

if ($script:_ArcLibChecksumsLoaded -eq $true) {
    return
}
$script:_ArcLibChecksumsLoaded = $true

$script:ArcKnotsVersion = '29.4.3.knots20260508'
$script:ArcRatumVersion = '0.1.74'
$script:ArcKnotsBaseUrl = "https://bitcoinknots.org/files/29.x/$($script:ArcKnotsVersion)"
$script:ArcRatumBaseUrl = "https://github.com/iohzrd/ratum/releases/download/v$($script:ArcRatumVersion)"
$script:ArcRatumCommit = 'b9ea9f605eba9ba5c7642aff1ceafa5ce4b8f62d'

function Set-ArcTls12Protocol {
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    } catch {
        $null = $_
    }
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor ([Net.SecurityProtocolType]12288)
    } catch {
        $null = $_
    }
}

function Get-ArcKnotsAsset {
    [CmdletBinding()]
    param(
        [string]$Os = 'windows',
        [string]$Arch = 'x86_64'
    )
    $osNorm = $Os.ToLowerInvariant()
    $archNorm = $Arch.ToLowerInvariant()
    if ($archNorm -eq 'amd64' -or $archNorm -eq 'x64') { $archNorm = 'x86_64' }

    if ($osNorm -ne 'windows' -or $archNorm -ne 'x86_64') {
        [Console]::Error.WriteLine("No pinned Windows Bitcoin Knots asset for $Os/$Arch")
        return $null
    }

    $filename = "bitcoin-$($script:ArcKnotsVersion)-win64-pgpverifiable.zip"
    return [PSCustomObject]@{
        Url      = "$($script:ArcKnotsBaseUrl)/$filename"
        Filename = $filename
        Sha256   = '3035ee70d108f6ff7fa76b99df9e261181da34a471b30946cf5a1e5e504ec709'
        Version  = $script:ArcKnotsVersion
    }
}

function Get-ArcRatumAsset {
    [CmdletBinding()]
    param(
        [string]$Os = 'windows',
        [string]$Arch = 'x86_64'
    )
    $osNorm = $Os.ToLowerInvariant()
    $archNorm = $Arch.ToLowerInvariant()
    if ($archNorm -eq 'amd64' -or $archNorm -eq 'x64') { $archNorm = 'x86_64' }

    if ($osNorm -ne 'windows' -or $archNorm -ne 'x86_64') {
        [Console]::Error.WriteLine("No pinned Windows ratum-gateway asset for $Os/$Arch")
        return $null
    }

    $filename = "ratum-gateway-$($script:ArcRatumVersion)-x86_64-windows.zip"
    return [PSCustomObject]@{
        Url      = "$($script:ArcRatumBaseUrl)/$filename"
        Filename = $filename
        Sha256   = '778298af64a7f3a3c293079cbbe2db06255ef86f5be484dc88d4fc635e25fb10'
        Version  = $script:ArcRatumVersion
    }
}

function Get-ArcFileSha256 {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )
    if ([string]::IsNullOrEmpty($Path) -or (-not (Test-Path -LiteralPath $Path -PathType Leaf))) {
        [Console]::Error.WriteLine("SHA-256 error: file not found: $Path")
        return $null
    }
    $hash = Get-FileHash -LiteralPath $Path -Algorithm SHA256
    return $hash.Hash.ToLowerInvariant()
}

function Format-ArcShortFingerprint {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Digest
    )
    $lc = $Digest.ToLowerInvariant()
    if ($lc -notmatch '^[0-9a-f]{64}$') {
        [Console]::Error.WriteLine('Fingerprint error: expected a 64-character SHA-256 hex digest.')
        return $null
    }
    return "$($lc.Substring(0, 4)) $($lc.Substring(4, 4)) $($lc.Substring(8, 4)) $($lc.Substring(12, 4))"
}

function Get-ArcFileFingerprint {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )
    $sha = Get-ArcFileSha256 -Path $Path
    if ([string]::IsNullOrEmpty($sha)) { return $null }
    return (Format-ArcShortFingerprint -Digest $sha)
}

function Test-ArcFileSha256 {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,
        [Parameter(Mandatory = $true)]
        [string]$ExpectedSha256
    )
    $expectedLc = $ExpectedSha256.ToLowerInvariant()
    if ($expectedLc -notmatch '^[0-9a-f]{64}$') {
        [Console]::Error.WriteLine('SHA-256 error: invalid expected digest format.')
        return $false
    }
    $actualLc = Get-ArcFileSha256 -Path $Path
    if ([string]::IsNullOrEmpty($actualLc)) {
        return $false
    }
    if ($actualLc -cne $expectedLc) {
        $name = [System.IO.Path]::GetFileName($Path)
        [Console]::Error.WriteLine("SHA-256 MISMATCH for $name - refusing to install a tampered or unexpected file.")
        [Console]::Error.WriteLine("  expected: $expectedLc")
        [Console]::Error.WriteLine("  actual  : $actualLc")
        [Console]::Error.WriteLine("  expected fingerprint: $(Format-ArcShortFingerprint -Digest $expectedLc)")
        [Console]::Error.WriteLine("  actual fingerprint  : $(Format-ArcShortFingerprint -Digest $actualLc)")
        return $false
    }
    return $true
}

function Test-ArcZipSafety {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$ZipPath,
        [Parameter(Mandatory = $true)]
        [string]$ExtractDir
    )
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $fullExtract = [System.IO.Path]::GetFullPath($ExtractDir)
    if (-not $fullExtract.EndsWith([System.IO.Path]::DirectorySeparatorChar.ToString())) {
        $fullExtract += [System.IO.Path]::DirectorySeparatorChar
    }

    $zip = [System.IO.Compression.ZipFile]::OpenRead($ZipPath)
    try {
        foreach ($entry in $zip.Entries) {
            $rawName = $entry.FullName
            if ([string]::IsNullOrEmpty($rawName)) { continue }
            $norm = $rawName.Replace('\', '/')
            if ($norm.StartsWith('/') -or ($norm -match '^[A-Za-z]:')) {
                [Console]::Error.WriteLine("Refusing archive: contains absolute path entry '$rawName'.")
                return $false
            }
            foreach ($seg in ($norm -split '/')) {
                if ($seg -eq '..') {
                    [Console]::Error.WriteLine("Refusing archive: contains '..' path traversal entry '$rawName'.")
                    return $false
                }
            }
            $destCandidate = [System.IO.Path]::GetFullPath((Join-Path $ExtractDir $rawName))
            $cmp = [System.StringComparison]::OrdinalIgnoreCase
            if (-not $destCandidate.StartsWith($fullExtract, $cmp)) {
                [Console]::Error.WriteLine("Refusing archive: entry '$rawName' escapes extraction directory.")
                return $false
            }
        }
    } finally {
        $zip.Dispose()
    }
    return $true
}

function Test-ArcWindowsBinarySmoke {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$BinaryPath
    )
    if ($env:ARC_SKIP_BINARY_SMOKE -eq '1') {
        return $true
    }
    if (-not (Test-Path -LiteralPath $BinaryPath -PathType Leaf)) {
        $name = [System.IO.Path]::GetFileName($BinaryPath)
        [Console]::Error.WriteLine("Error: $name disappeared after extraction (Windows Defender or antivirus may have quarantined it).")
        [Console]::Error.WriteLine('  Verify the release SHA-256 against SHA256SUMS, then allow the ArcXBT bin folder in Windows Security if falsely flagged.')
        return $false
    }

    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $BinaryPath
        $psi.Arguments = '--version'
        $psi.UseShellExecute = $false
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.CreateNoWindow = $true
        $proc = [System.Diagnostics.Process]::Start($psi)
        if (-not $proc.WaitForExit(10000)) {
            try { $proc.Kill() } catch { $null = $_ }
            [Console]::Error.WriteLine("Error: $([System.IO.Path]::GetFileName($BinaryPath)) --version timed out.")
            return $false
        }
        if ($proc.ExitCode -ne 0) {
            $binName = [System.IO.Path]::GetFileName($BinaryPath)
            # 0xC0000135 (-1073741515) = STATUS_DLL_NOT_FOUND (typically missing vcruntime140.dll)
            if ($proc.ExitCode -eq -1073741515 -or $proc.ExitCode -eq 3221225781) {
                [Console]::Error.WriteLine("Error: $binName failed to start (missing DLL, exit code 0xC0000135).")
                [Console]::Error.WriteLine('  Install the official Microsoft Visual C++ 2015-2022 Redistributable (x64):')
                [Console]::Error.WriteLine('  https://aka.ms/vs/17/release/vc_redist.x64.exe')
                [Console]::Error.WriteLine('  Or run: winget install --id Microsoft.VCRedist.2015+.x64')
                return $false
            }
            [Console]::Error.WriteLine("Error: $binName --version exited with code $($proc.ExitCode).")
            return $false
        }
        return $true
    } catch {
        $binName = [System.IO.Path]::GetFileName($BinaryPath)
        [Console]::Error.WriteLine("Error: unable to execute $binName --version ($($_.Exception.Message)). Antivirus or App Control may have blocked it.")
        return $false
    }
}

function Invoke-ArcDownloadAndVerify {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Url,
        [Parameter(Mandatory = $true)]
        [string]$Filename,
        [Parameter(Mandatory = $true)]
        [string]$ExpectedSha256,
        [Parameter(Mandatory = $true)]
        [string]$DestDir,
        [string[]]$WantedBinaries = @()
    )

    if ([string]::IsNullOrEmpty($Filename) -or $Filename -match '[/\\]' -or $Filename -eq '.' -or $Filename -eq '..') {
        [Console]::Error.WriteLine("Refusing unsafe archive filename: $Filename")
        return $false
    }

    $isFileUrl = $Url.StartsWith('file://', [System.StringComparison]::OrdinalIgnoreCase)
    $isHttpsUrl = $Url.StartsWith('https://', [System.StringComparison]::OrdinalIgnoreCase)
    if ($isFileUrl) {
        if ($env:ARC_ALLOW_FILE_URL -ne '1') {
            [Console]::Error.WriteLine('Refusing file:// URL without ARC_ALLOW_FILE_URL=1 (tests only).')
            return $false
        }
    } elseif (-not $isHttpsUrl) {
        [Console]::Error.WriteLine("Refusing non-HTTPS download URL: $Url")
        return $false
    }

    if (-not (Test-Path -LiteralPath $DestDir)) {
        New-Item -ItemType Directory -Path $DestDir -Force | Out-Null
    }

    $tmpDir = Join-Path ([System.IO.Path]::GetTempPath()) ("arcxbt-" + [System.Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $tmpDir -Force | Out-Null
    $extractDir = Join-Path $tmpDir 'extract'
    New-Item -ItemType Directory -Path $extractDir -Force | Out-Null

    try {
        $archivePath = Join-Path $tmpDir $Filename

        if ($isFileUrl) {
            $localSrc = ([System.Uri]$Url).LocalPath
            if (-not (Test-Path -LiteralPath $localSrc -PathType Leaf)) {
                [Console]::Error.WriteLine("Download error: local test file not found: $localSrc")
                return $false
            }
            Copy-Item -LiteralPath $localSrc -Destination $archivePath -Force
        } else {
            Set-ArcTls12Protocol
            $curlExe = $null
            if ($env:SystemRoot) {
                $sysCurl = Join-Path $env:SystemRoot 'System32\curl.exe'
                if (Test-Path -LiteralPath $sysCurl -PathType Leaf) {
                    $curlExe = $sysCurl
                }
            }
            if (-not $curlExe) {
                $cmd = Get-Command curl.exe -ErrorAction SilentlyContinue
                if ($cmd) { $curlExe = $cmd.Source }
            }

            if ($curlExe) {
                # Resumable (-C -) HTTPS download for unreliable or metered connections.
                & $curlExe --proto '=https' --proto-redir '=https' -fsSL -C - --retry 5 --retry-delay 2 --connect-timeout 15 --max-time 600 -o $archivePath $Url
                if ($LASTEXITCODE -ne 0) {
                    [Console]::Error.WriteLine("Download failed for $Filename (curl exit code $LASTEXITCODE).")
                    return $false
                }
            } else {
                $prevProg = $ProgressPreference
                $ProgressPreference = 'SilentlyContinue'
                try {
                    Invoke-WebRequest -Uri $Url -OutFile $archivePath -UseBasicParsing -TimeoutSec 600
                } finally {
                    $ProgressPreference = $prevProg
                }
            }
        }

        if (-not (Test-ArcFileSha256 -Path $archivePath -ExpectedSha256 $ExpectedSha256)) {
            [Console]::Error.WriteLine("Aborting: checksum verification failed for $Filename. The download was not extracted or installed.")
            return $false
        }

        $actualSha = Get-ArcFileSha256 -Path $archivePath
        $actualFp = Format-ArcShortFingerprint -Digest $actualSha
        Write-Host "SHA-256 verified for $Filename"
        Write-Host "  SHA-256     : $actualSha"
        Write-Host "  fingerprint : $actualFp"

        if (-not (Test-ArcZipSafety -ZipPath $archivePath -ExtractDir $extractDir)) {
            return $false
        }

        Add-Type -AssemblyName System.IO.Compression.FileSystem
        [System.IO.Compression.ZipFile]::ExtractToDirectory($archivePath, $extractDir)

        $candidates = if ($WantedBinaries.Count -gt 0) {
            $WantedBinaries
        } else {
            @('bitcoind.exe', 'bitcoin-cli.exe', 'ratum-gateway.exe')
        }

        $installedCount = 0
        foreach ($binName in $candidates) {
            $found = Get-ChildItem -LiteralPath $extractDir -Recurse -File -Filter $binName | Select-Object -First 1
            if ($found) {
                $stagePath = Join-Path $DestDir (".tmp." + [System.Guid]::NewGuid().ToString('N') + ".exe")
                $targetPath = Join-Path $DestDir $binName
                Copy-Item -LiteralPath $found.FullName -Destination $stagePath -Force
                try {
                    $onWin = ($PSVersionTable.PSEdition -eq 'Desktop') -or
                             (($null -ne $IsWindows) -and [bool]$IsWindows) -or
                             ([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT)
                    if ($onWin -and (Get-Command Unblock-File -ErrorAction SilentlyContinue)) {
                        try { Unblock-File -LiteralPath $stagePath -ErrorAction SilentlyContinue } catch { $null = $_ }
                    }
                    if (-not (Test-ArcWindowsBinarySmoke -BinaryPath $stagePath)) {
                        Remove-Item -LiteralPath $stagePath -Force -ErrorAction SilentlyContinue
                        return $false
                    }
                    Move-Item -LiteralPath $stagePath -Destination $targetPath -Force
                    $installedCount++
                } catch {
                    Remove-Item -LiteralPath $stagePath -Force -ErrorAction SilentlyContinue
                    throw
                }
            } elseif ($WantedBinaries.Count -gt 0) {
                [Console]::Error.WriteLine("Expected binary `"$binName`" not found in archive $Filename")
                return $false
            }
        }

        if ($installedCount -eq 0) {
            [Console]::Error.WriteLine("No installable binaries found in archive $Filename")
            return $false
        }
        return $true
    } finally {
        if (Test-Path -LiteralPath $tmpDir) {
            Remove-Item -LiteralPath $tmpDir -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}
