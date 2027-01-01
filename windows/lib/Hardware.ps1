# windows/lib/Hardware.ps1 - Windows hardware detection, low-RAM/compact profile
# selection (tuned for mainstream and budget Windows 10/11 PCs), LAN IP detection,
# and preflight checks including VCRUNTIME140.dll detection for ratum-gateway.exe.
# Compatible with Windows PowerShell 5.1+ and PowerShell 7+. Safe to dot-source.

if ($script:_ArcLibHardwareLoaded -eq $true) {
    return
}
$script:_ArcLibHardwareLoaded = $true

function Test-ArcIsWindows {
    if ($PSVersionTable.PSEdition -eq 'Desktop') {
        return $true
    }
    if ($null -ne $IsWindows) {
        return [bool]$IsWindows
    }
    return ([System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT)
}

function Get-ArcDefaultConfigDir {
    param(
        [string]$Mode = 'local'
    )
    if ($Mode -eq 'vps' -and (Test-ArcIsWindows)) {
        if (-not [string]::IsNullOrEmpty($env:ProgramData)) {
            return (Join-Path $env:ProgramData 'ArcXBT')
        }
    }
    if (-not [string]::IsNullOrEmpty($env:LOCALAPPDATA)) {
        return (Join-Path $env:LOCALAPPDATA 'ArcXBT')
    }
    if (-not [string]::IsNullOrEmpty($env:USERPROFILE)) {
        return (Join-Path $env:USERPROFILE '.arcxbt')
    }
    return (Join-Path $HOME '.arcxbt')
}

function Get-ArcDriveFreeGb {
    param(
        [string]$TargetPath = ''
    )
    if (-not [string]::IsNullOrEmpty($env:ARC_TEST_DISK_FREE_GB)) {
        $parsed = 0
        if ([int]::TryParse($env:ARC_TEST_DISK_FREE_GB, [ref]$parsed)) {
            return $parsed
        }
    }

    $probe = $TargetPath
    if ([string]::IsNullOrEmpty($probe)) {
        $probe = Get-ArcDefaultConfigDir -Mode 'local'
    }

    try {
        $root = [System.IO.Path]::GetPathRoot($probe)
        if (-not [string]::IsNullOrEmpty($root)) {
            $driveInfo = New-Object System.IO.DriveInfo($root)
            if ($driveInfo.IsReady) {
                return [int][Math]::Floor($driveInfo.AvailableFreeSpace / 1GB)
            }
        }
    } catch {
        $null = $_
    }
    return 0
}

function Get-ArcAlternateDrive {
    param(
        [int]$MinFreeGb = 12,
        [string]$ExcludeRoot = ''
    )
    $results = @()
    if (-not (Test-ArcIsWindows)) {
        return $results
    }
    try {
        foreach ($d in [System.IO.DriveInfo]::GetDrives()) {
            if ($d.IsReady -and $d.DriveType -eq [System.IO.DriveType]::Fixed) {
                $freeGb = [int][Math]::Floor($d.AvailableFreeSpace / 1GB)
                if ($freeGb -ge $MinFreeGb -and ($d.Name -ne $ExcludeRoot)) {
                    $results += [PSCustomObject]@{
                        Root   = $d.Name
                        FreeGb = $freeGb
                    }
                }
            }
        }
    } catch {
        $null = $_
    }
    return $results
}

function Get-ArcPlatformInfo {
    [CmdletBinding()]
    param(
        [string]$ConfigDir = ''
    )

    $arch = 'x86_64'
    if (-not [string]::IsNullOrEmpty($env:ARC_TEST_ARCH)) {
        $rawArch = $env:ARC_TEST_ARCH.ToLowerInvariant()
        if ($rawArch -eq 'amd64' -or $rawArch -eq 'x86_64' -or $rawArch -eq 'x64') {
            $arch = 'x86_64'
        } else {
            [Console]::Error.WriteLine("Unsupported Windows CPU architecture: $($env:ARC_TEST_ARCH) (native Windows installer requires 64-bit x86_64).")
            return $null
        }
    } elseif (Test-ArcIsWindows) {
        if (-not [System.Environment]::Is64BitOperatingSystem) {
            [Console]::Error.WriteLine('Unsupported Windows architecture: 32-bit Windows is not supported (requires 64-bit Windows 10/11 x86_64).')
            return $null
        }
        $procArch = ($env:PROCESSOR_ARCHITECTURE + '').ToLowerInvariant()
        $wowArch = ($env:PROCESSOR_ARCHITEW6432 + '').ToLowerInvariant()
        if ($procArch -eq 'arm64' -or $wowArch -eq 'arm64') {
            [Console]::Error.WriteLine('Notice: Windows ARM64 detected. Native x86_64 binaries may run via Windows x64 emulation, though x86_64 is the tested target.')
        }
    }

    $distro = 'Windows'
    $cpuBrand = 'Unknown CPU'
    $cpuCores = [System.Environment]::ProcessorCount
    $ramMb = 0
    $hasBattery = $false

    if (-not [string]::IsNullOrEmpty($env:ARC_TEST_OS_CAPTION)) {
        $distro = $env:ARC_TEST_OS_CAPTION
    } elseif (Test-ArcIsWindows) {
        try {
            $osObj = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
            if ($osObj -and -not [string]::IsNullOrEmpty($osObj.Caption)) {
                $distro = "$($osObj.Caption.Trim()) ($($osObj.Version))"
            }
        } catch {
            $distro = "Windows $([System.Environment]::OSVersion.Version)"
        }
    }

    if (-not [string]::IsNullOrEmpty($env:ARC_TEST_CPU_BRAND)) {
        $cpuBrand = $env:ARC_TEST_CPU_BRAND
    } elseif (Test-ArcIsWindows) {
        try {
            $cpuObj = Get-CimInstance -ClassName Win32_Processor -ErrorAction Stop | Select-Object -First 1
            if ($cpuObj -and -not [string]::IsNullOrEmpty($cpuObj.Name)) {
                $cpuBrand = $cpuObj.Name.Trim()
            }
        } catch {
            $cpuBrand = 'Windows x86_64'
        }
    }

    if (-not [string]::IsNullOrEmpty($env:ARC_TEST_CORES)) {
        $parsedCores = 1
        if ([int]::TryParse($env:ARC_TEST_CORES, [ref]$parsedCores)) {
            $cpuCores = $parsedCores
        }
    }
    if ($cpuCores -lt 1) { $cpuCores = 1 }

    if (-not [string]::IsNullOrEmpty($env:ARC_TEST_RAM_MB)) {
        $parsedRam = 0
        if ([int]::TryParse($env:ARC_TEST_RAM_MB, [ref]$parsedRam)) {
            $ramMb = $parsedRam
        }
    } elseif (Test-ArcIsWindows) {
        try {
            $csObj = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction Stop
            if ($csObj -and $csObj.TotalPhysicalMemory -gt 0) {
                $ramMb = [int][Math]::Floor($csObj.TotalPhysicalMemory / 1MB)
            }
        } catch {
            $ramMb = 0
        }
    }

    if (-not [string]::IsNullOrEmpty($env:ARC_TEST_HAS_BATTERY)) {
        $hasBattery = ($env:ARC_TEST_HAS_BATTERY -eq 'true' -or $env:ARC_TEST_HAS_BATTERY -eq '1')
    } elseif (Test-ArcIsWindows) {
        try {
            $bat = Get-CimInstance -ClassName Win32_Battery -ErrorAction Stop
            if ($null -ne $bat) {
                $hasBattery = $true
            }
        } catch {
            $hasBattery = $false
        }
    }

    $diskFreeGb = Get-ArcDriveFreeGb -TargetPath $ConfigDir

    return [PSCustomObject]@{
        Os         = 'windows'
        Arch       = $arch
        Distro     = $distro
        CpuBrand   = $cpuBrand
        CpuCores   = $cpuCores
        RamMb      = $ramMb
        DiskFreeGb = $diskFreeGb
        HasBattery = $hasBattery
    }
}

function Select-ArcHardwareProfile {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [PSCustomObject]$Platform,
        [string]$Mode = 'local',
        [AllowEmptyString()]
        [string]$OverridePruneMb = ''
    )

    $profileName = ''
    $pruneMb = 5500
    $dbcacheMb = 256
    $par = 2
    $maxMempoolMb = 150
    $maxConnections = 16
    $txindex = 0

    switch ($Mode) {
        'vps' {
            $profileName = 'Dedicated Cloud Node (Windows Server)'
            $pruneMb = 0
            $dbcacheMb = 1024
            $par = 0
            $maxMempoolMb = 300
            $maxConnections = 40
        }
        'local' {
            if ($Platform.RamMb -gt 0 -and $Platform.RamMb -lt 8000) {
                # Low-RAM / Compact profile for 4-6 GB budget Windows PCs.
                $profileName = 'Windows Compact / Low-RAM (< 8 GB)'
                $pruneMb = 5500
                $dbcacheMb = 128
                $par = 1
                $maxMempoolMb = 50
                $maxConnections = 12
            } elseif ((-not $Platform.HasBattery) -and $Platform.RamMb -ge 16000 -and $Platform.DiskFreeGb -ge 25) {
                $profileName = 'Windows Desktop / Home Server'
                $pruneMb = 10000
                $dbcacheMb = 1024
                $par = 4
                $maxMempoolMb = 300
                $maxConnections = 24
            } else {
                $profileName = 'Windows Laptop / Standard'
                $pruneMb = 5500
                $dbcacheMb = 256
                $par = 2
                $maxMempoolMb = 150
                $maxConnections = 16
            }
        }
        default {
            [Console]::Error.WriteLine("Invalid mode: $Mode (expected local or vps)")
            return $null
        }
    }

    if (-not [string]::IsNullOrEmpty($OverridePruneMb)) {
        $parsed = -1
        if (-not [int]::TryParse($OverridePruneMb, [ref]$parsed) -or $parsed -lt 0) {
            [Console]::Error.WriteLine('Invalid --prune-mb value: must be 0 (full node) or an integer >= 550')
            return $null
        }
        if ($parsed -ne 0 -and $parsed -lt 550) {
            [Console]::Error.WriteLine("Invalid --prune-mb value ($parsed): minimum prune size is 550 MB (or 0 for full node)")
            return $null
        }
        $pruneMb = $parsed
    }

    # Hard consensus/startup invariant: never enable txindex=1 when prune > 0.
    if ($Mode -eq 'vps' -and $pruneMb -eq 0) {
        $txindex = 1
    } else {
        $txindex = 0
    }

    return [PSCustomObject]@{
        ProfileName         = $profileName
        PruneMb             = $pruneMb
        DbcacheMb           = $dbcacheMb
        Par                 = $par
        MaxMempoolMb        = $maxMempoolMb
        MaxConnections      = $maxConnections
        TxIndex             = $txindex
        BlockMaxWeight      = 785000
        BlockReservedWeight = 66000
    }
}

function Get-ArcLanIP {
    [CmdletBinding()]
    param()

    if (-not [string]::IsNullOrEmpty($env:ARC_TEST_LAN_IP)) {
        return $env:ARC_TEST_LAN_IP
    }

    if (Test-ArcIsWindows) {
        try {
            $route = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction Stop |
                Sort-Object -Property RouteMetric, InterfaceMetric |
                Select-Object -First 1
            if ($route) {
                $ipObj = Get-NetIPAddress -InterfaceIndex $route.InterfaceIndex -AddressFamily IPv4 -ErrorAction Stop |
                    Where-Object { $_.IPAddress -notmatch '^127\.' -and $_.IPAddress -notmatch '^169\.254\.' } |
                    Select-Object -First 1
                if ($ipObj -and $ipObj.IPAddress -match '^([0-9]{1,3}\.){3}[0-9]{1,3}$') {
                    return $ipObj.IPAddress
                }
            }
        } catch {
            $null = $_
        }
    }

    try {
        $addrs = [System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() |
            Where-Object {
                $_.OperationalStatus -eq [System.Net.NetworkInformation.OperationalStatus]::Up -and
                $_.NetworkInterfaceType -ne [System.Net.NetworkInformation.NetworkInterfaceType]::Loopback
            } |
            ForEach-Object { $_.GetIPProperties().UnicastAddresses } |
            Where-Object {
                $_.Address.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork -and
                $_.Address.IPAddressToString -notmatch '^127\.' -and
                $_.Address.IPAddressToString -notmatch '^169\.254\.'
            } |
            Select-Object -First 1
        if ($addrs) {
            return $addrs.Address.IPAddressToString
        }
    } catch {
        $null = $_
    }
    return '127.0.0.1'
}

function Test-ArcVcRuntime {
    [CmdletBinding()]
    param()

    if (-not [string]::IsNullOrEmpty($env:ARC_TEST_VCRUNTIME_PRESENT)) {
        return ($env:ARC_TEST_VCRUNTIME_PRESENT -eq 'true' -or $env:ARC_TEST_VCRUNTIME_PRESENT -eq '1')
    }
    if (-not (Test-ArcIsWindows)) {
        return $true
    }
    $sysRoot = $env:SystemRoot
    if ([string]::IsNullOrEmpty($sysRoot)) {
        $sysRoot = 'C:\Windows'
    }
    return (Test-Path -LiteralPath (Join-Path $sysRoot 'System32\vcruntime140.dll'))
}

function Test-ArcPreflight {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [PSCustomObject]$Platform,
        [Parameter(Mandatory = $true)]
        [PSCustomObject]$Profile,
        [switch]$DryRun
    )

    $minGb = 12
    if ($Profile.PruneMb -eq 0) {
        $minGb = 25
    } elseif ($Profile.PruneMb -gt 5500) {
        $minGb = 16
    } elseif ($Profile.PruneMb -le 2000) {
        $minGb = 6
    }

    if ($Platform.DiskFreeGb -lt $minGb) {
        $altDrives = @(Get-ArcAlternateDrive -MinFreeGb $minGb)
        $altHint = ''
        if ($altDrives.Count -gt 0) {
            $driveList = ($altDrives | ForEach-Object { "$($_.Root) ($($_.FreeGb) GB free)" }) -join ', '
            $altHint = " Available drives with enough space: $driveList (pass --config-dir D:\ArcXBT)."
        }
        if ($DryRun.IsPresent) {
            [Console]::Error.WriteLine("Preflight warning: $($Platform.DiskFreeGb) GB free disk detected; at least $minGb GB is recommended for this profile.$altHint")
        } else {
            [Console]::Error.WriteLine("Preflight error: $($Platform.DiskFreeGb) GB free disk detected; at least $minGb GB is required for this profile.$altHint")
            return $false
        }
    }

    if (-not (Test-ArcVcRuntime)) {
        [Console]::Error.WriteLine('Preflight warning: Microsoft Visual C++ Runtime (vcruntime140.dll) was not found in System32.')
        [Console]::Error.WriteLine('  ratum-gateway.exe requires the official Microsoft VC++ 2015-2022 Redistributable (x64):')
        [Console]::Error.WriteLine('  Download: https://aka.ms/vs/17/release/vc_redist.x64.exe')
        [Console]::Error.WriteLine('  Or run  : winget install --id Microsoft.VCRedist.2015+.x64')
    }

    return $true
}
