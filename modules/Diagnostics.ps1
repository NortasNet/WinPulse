# WinPulse - Modular System Diagnostics & Per-Component Test Suite (v1.2)
# Strictly read-only (except optional Invoke-DiskMiniBenchmark temp file, deleted immediately).
# Uses language-independent CIM counters for Russian & English Windows 10/11.

Set-StrictMode -Version Latest

function Get-RegValueOrNull {
    param(
        [string]$Path,
        [string]$Name
    )
    try {
        if (-not (Test-Path -LiteralPath $Path)) { return $null }
        $k = Get-Item -LiteralPath $Path -ErrorAction SilentlyContinue
        if ($null -eq $k) { return $null }
        if ($k.GetValueNames() -contains $Name) {
            return $k.GetValue($Name)
        }
    } catch { }
    return $null
}

function Get-FolderSizeBytes {
    param([string]$Path)
    if (-not (Test-Path -LiteralPath $Path)) { return [int64]0 }
    try {
        $sum = (Get-ChildItem -LiteralPath $Path -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum
        if ($null -eq $sum) { return [int64]0 }
        return [int64]$sum
    } catch {
        return [int64]0
    }
}

function Get-GpuVramGB {
    param(
        [string]$GpuName,
        $AdapterRamFallback
    )
    try {
        $classPath = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
        $subKeys = @(Get-ChildItem -LiteralPath $classPath -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -match '^\d{4}$' })
        foreach ($sk in $subKeys) {
            $desc = Get-RegValueOrNull -Path $sk.PSPath -Name 'DriverDesc'
            if ($desc -and ([string]$desc -eq $GpuName -or $GpuName -like "*$desc*")) {
                $qw = Get-RegValueOrNull -Path $sk.PSPath -Name 'HardwareInformation.qwMemorySize'
                if ($null -ne $qw) {
                    if ($qw -is [byte[]]) {
                        if ($qw.Length -ge 8) {
                            $val = [BitConverter]::ToUInt64($qw, 0)
                            if ($val -gt 0) { return [math]::Round($val / 1GB, 1) }
                        }
                    } else {
                        $val = [double]$qw
                        if ($val -gt 0) { return [math]::Round($val / 1GB, 1) }
                    }
                }
            }
        }
    } catch { }
    if ($null -ne $AdapterRamFallback -and [double]$AdapterRamFallback -gt 0) {
        return [math]::Round([double]$AdapterRamFallback / 1GB, 1)
    }
    return 0
}

function Get-RamTypeName {
    param($SmbiosType, $LegacyType)
    $code = if ($null -ne $SmbiosType -and [int]$SmbiosType -gt 0) { [int]$SmbiosType } elseif ($null -ne $LegacyType) { [int]$LegacyType } else { 0 }
    switch ($code) {
        20 { return 'DDR' }
        21 { return 'DDR2' }
        24 { return 'DDR3' }
        26 { return 'DDR4' }
        30 { return 'LPDDR4' }
        34 { return 'DDR5' }
        35 { return 'LPDDR5' }
        default { return 'Unknown' }
    }
}

function Test-PendingReboot {
    $reasons = @()
    if (Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') {
        $reasons += 'CBS'
    }
    if (Test-Path -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') {
        $reasons += 'WindowsUpdate'
    }
    return @($reasons)
}

function Test-WinPulseCpu {
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
    $info = [pscustomobject]@{
        Name           = ([string]$cpu.Name).Trim()
        Cores          = [int]$cpu.NumberOfCores
        Threads        = [int]$cpu.NumberOfLogicalProcessors
        BaseMHz        = [int]$cpu.MaxClockSpeed
        CurrentMHz     = [int]$cpu.CurrentClockSpeed
        LoadPct        = if ($null -ne $cpu.LoadPercentage) { [int]$cpu.LoadPercentage } else { 0 }
        L3CacheMB      = if ($null -ne $cpu.L3CacheSize -and [int]$cpu.L3CacheSize -gt 0) { [math]::Round([int]$cpu.L3CacheSize / 1024, 1) } else { 0 }
        Virtualization = [bool]$cpu.VirtualizationFirmwareEnabled
    }
    $topCpu = @()
    try {
        $null = Get-CimInstance Win32_PerfFormattedData_PerfProc_Process -ErrorAction SilentlyContinue
        Start-Sleep -Milliseconds 600
        $topCpu = @(Get-CimInstance Win32_PerfFormattedData_PerfProc_Process -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -notin @('_Total', 'Idle') } |
            Sort-Object PercentProcessorTime -Descending |
            Select-Object -First 6 |
            ForEach-Object {
                [pscustomobject]@{
                    Name   = [string]$_.Name
                    PID    = [int]$_.IDProcess
                    CpuPct = [math]::Round([double]$_.PercentProcessorTime / [math]::Max(1, $info.Threads), 1)
                }
            })
    } catch { }
    $win32Prio = Get-RegValueOrNull -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' -Name 'Win32PrioritySeparation'
    $pwrThrottle = Get-RegValueOrNull -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling' -Name 'PowerThrottlingOff'
    return [pscustomobject]@{
        CPU                = $info
        TopCpu             = $topCpu
        Win32Priority      = $win32Prio
        PowerThrottlingOff = $pwrThrottle
    }
}

function Test-WinPulseGpu {
    $gpus = @()
    foreach ($vc in @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue)) {
        $vramGB = Get-GpuVramGB -GpuName ([string]$vc.Name) -AdapterRamFallback $vc.AdapterRAM
        $drvDate = $null
        $drvAgeDays = $null
        if ($vc.DriverDate) {
            try {
                $drvDate = ([datetime]$vc.DriverDate).ToString('yyyy-MM-dd')
                $drvAgeDays = [int]((Get-Date) - [datetime]$vc.DriverDate).TotalDays
            } catch { }
        }
        $res = if ($vc.CurrentHorizontalResolution -and $vc.CurrentVerticalResolution) {
            "$($vc.CurrentHorizontalResolution)x$($vc.CurrentVerticalResolution)"
        } else { 'n/a' }
        $gpus += [pscustomobject]@{
            Name           = ([string]$vc.Name).Trim()
            VramGB         = $vramGB
            DriverVersion  = [string]$vc.DriverVersion
            DriverDate     = if ($drvDate) { $drvDate } else { 'n/a' }
            DriverAgeDays  = $drvAgeDays
            Resolution     = $res
            RefreshHz      = if ($vc.CurrentRefreshRate) { [int]$vc.CurrentRefreshRate } else { $null }
            Status         = [string]$vc.Status
            IsBasicAdapter = ([string]$vc.Name -match 'Microsoft Basic Display')
        }
    }
    $hagsRaw = Get-RegValueOrNull -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name 'HwSchMode'
    $hagsStatus = switch ($hagsRaw) { 2 { 'ВКЛ' } 1 { 'ВЫКЛ' } default { 'По умолчанию' } }
    $gameBar = Get-RegValueOrNull -Path 'HKCU:\SOFTWARE\Microsoft\GameBar' -Name 'UseNexusForGameBarEnabled'
    $shaderMB = [math]::Round((
        (Get-FolderSizeBytes -Path (Join-Path $env:LOCALAPPDATA 'D3DSCache')) +
        (Get-FolderSizeBytes -Path (Join-Path $env:LOCALAPPDATA 'NVIDIA\DXCache')) +
        (Get-FolderSizeBytes -Path (Join-Path $env:LOCALAPPDATA 'AMD\DxCache'))
    ) / 1MB, 1)

    return [pscustomobject]@{
        GPUs        = $gpus
        HagsRaw     = $hagsRaw
        HagsStatus  = $hagsStatus
        GameBar     = $gameBar
        ShaderMB    = $shaderMB
    }
}

function Test-WinPulseRam {
    $os = Get-CimInstance Win32_OperatingSystem
    $cs = Get-CimInstance Win32_ComputerSystem
    $totalRamGB = [math]::Round($os.TotalVisibleMemorySize / 1MB, 2)
    $freeRamGB  = [math]::Round($os.FreePhysicalMemory / 1MB, 2)
    $usedRamPct = if ($totalRamGB -gt 0) { [math]::Round((($totalRamGB - $freeRamGB) / $totalRamGB) * 100, 1) } else { 0 }

    $memArr = Get-CimInstance Win32_PhysicalMemoryArray -ErrorAction SilentlyContinue | Select-Object -First 1
    $ramTotalSlots = if ($memArr -and $memArr.MemoryDevices) { [int]$memArr.MemoryDevices } else { 0 }
    $ramSticks = @(Get-CimInstance Win32_PhysicalMemory -ErrorAction SilentlyContinue | ForEach-Object {
        $smbiosT = if ($_.PSObject.Properties['SMBIOSMemoryType']) { $_.SMBIOSMemoryType } else { 0 }
        $legacyT = if ($_.PSObject.Properties['MemoryType']) { $_.MemoryType } else { 0 }
        $cfgClk = if ($_.PSObject.Properties['ConfiguredClockSpeed'] -and $_.ConfiguredClockSpeed) { [int]$_.ConfiguredClockSpeed } else { [int]$_.Speed }
        [pscustomobject]@{
            Slot         = [string]$_.DeviceLocator
            SizeGB       = [math]::Round([double]$_.Capacity / 1GB, 1)
            Type         = Get-RamTypeName -SmbiosType $smbiosT -LegacyType $legacyT
            RatedMHz     = if ($_.Speed) { [int]$_.Speed } else { 0 }
            ActualMHz    = $cfgClk
            Manufacturer = ([string]$_.Manufacturer).Trim()
        }
    })

    $memCompression = $null
    try { $memCompression = [bool](Get-MMAgent -ErrorAction Stop).MemoryCompression } catch { }

    $pfUsage = @(Get-CimInstance Win32_PageFileUsage -ErrorAction SilentlyContinue | ForEach-Object {
        [pscustomobject]@{
            Name           = [string]$_.Name
            AllocatedMB    = [int]$_.AllocatedBaseSize
            CurrentUsageMB = [int]$_.CurrentUsage
            PeakUsageMB    = [int]$_.PeakUsage
            TempPageFile   = [bool]$_.TempPageFile
        }
    })

    $topRam = @(Get-Process -ErrorAction SilentlyContinue |
        Sort-Object WorkingSet64 -Descending |
        Select-Object -First 8 |
        ForEach-Object {
            [pscustomobject]@{
                Name   = $_.ProcessName
                Id     = $_.Id
                RAM_MB = [math]::Round($_.WorkingSet64 / 1MB, 1)
            }
        })

    return [pscustomobject]@{
        TotalRamGB        = $totalRamGB
        FreeRamGB         = $freeRamGB
        UsedRamPct        = $usedRamPct
        RamTotalSlots     = $ramTotalSlots
        RamSticks         = $ramSticks
        MemoryCompression = $memCompression
        AutoPagefile      = [bool]$cs.AutomaticManagedPagefile
        Pagefiles         = $pfUsage
        TopRam            = $topRam
    }
}

function Invoke-DiskMiniBenchmark {
    param(
        [string]$DriveLetter = 'C',
        [int]$SizeMB = 256
    )
    $dl = $DriveLetter.TrimEnd(':', '\').ToUpperInvariant()
    $sz = [math]::Max(16, [math]::Min(512, $SizeMB))
    $vol = Get-Volume -DriveLetter $dl -ErrorAction Stop
    $freeMB = [math]::Round($vol.SizeRemaining / 1MB, 0)
    if ($freeMB -lt ($sz + 512)) {
        throw "Недостаточно свободного места на ${dl}: ($freeMB МБ, нужно минимум $($sz + 512) МБ)."
    }

    $sysDl = $env:SystemDrive.TrimEnd(':').ToUpperInvariant()
    $tmpDir = if ($dl -eq $sysDl -and (Test-Path -LiteralPath $env:TEMP)) { $env:TEMP } else { "${dl}:\" }
    $tmpFile = Join-Path $tmpDir ".winpulse_bench_$(Get-Random).tmp"
    $bufSize = 1048576 # 1 MB
    $buf = New-Object byte[] $bufSize
    $rng = New-Object System.Random
    $rng.NextBytes($buf)

    try {
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        $fs = New-Object System.IO.FileStream(
            $tmpFile,
            [System.IO.FileMode]::CreateNew,
            [System.IO.FileAccess]::Write,
            [System.IO.FileShare]::None,
            $bufSize,
            [System.IO.FileOptions]::WriteThrough
        )
        try {
            for ($i = 0; $i -lt $sz; $i++) {
                $fs.Write($buf, 0, $bufSize)
            }
            $fs.Flush($true)
        } finally {
            $fs.Dispose()
        }
        $sw.Stop()
        $writeMBs = [math]::Round($sz / [math]::Max(0.001, $sw.Elapsed.TotalSeconds), 1)

        $sw.Restart()
        $fsR = New-Object System.IO.FileStream(
            $tmpFile,
            [System.IO.FileMode]::Open,
            [System.IO.FileAccess]::Read,
            [System.IO.FileShare]::Read,
            $bufSize,
            [System.IO.FileOptions]::SequentialScan
        )
        try {
            while ($fsR.Read($buf, 0, $bufSize) -gt 0) { }
        } finally {
            $fsR.Dispose()
        }
        $sw.Stop()
        $readMBs = [math]::Round($sz / [math]::Max(0.001, $sw.Elapsed.TotalSeconds), 1)

        return [pscustomobject]@{
            Drive    = "${dl}:"
            SizeMB   = $sz
            WriteMBs = $writeMBs
            ReadMBs  = $readMBs
            Note     = 'WriteThrough запись; последовательное чтение может частично ускоряться кэшем ОЗУ.'
        }
    } finally {
        if (Test-Path -LiteralPath $tmpFile) {
            Remove-Item -LiteralPath $tmpFile -Force -ErrorAction SilentlyContinue
        }
    }
}

function Test-WinPulseDisk {
    param(
        [switch]$IncludeBenchmark,
        [string]$BenchDrive = ''
    )
    $disks = @()
    $hasSsd = $false
    $hasHdd = $false
    foreach ($pd in @(Get-PhysicalDisk -ErrorAction SilentlyContinue)) {
        $rel = $null
        try { $rel = $pd | Get-StorageReliabilityCounter -ErrorAction Stop } catch { }
        if ($pd.MediaType -eq 'SSD') { $hasSsd = $true }
        if ($pd.MediaType -eq 'HDD') { $hasHdd = $true }
        $disks += [pscustomobject]@{
            DeviceId          = [string]$pd.DeviceId
            FriendlyName      = [string]$pd.FriendlyName
            MediaType         = [string]$pd.MediaType
            BusType           = [string]$pd.BusType
            SizeGB            = [math]::Round($pd.Size / 1GB, 1)
            HealthStatus      = [string]$pd.HealthStatus
            FirmwareVersion   = [string]$pd.FirmwareVersion
            Temperature       = if ($rel) { $rel.Temperature } else { $null }
            Wear              = if ($rel) { $rel.Wear } else { $null }
            PowerOnHours      = if ($rel) { $rel.PowerOnHours } else { $null }
            ReadErrors        = if ($rel) { $rel.ReadErrorsTotal } else { $null }
            ReadLatencyMaxMs  = if ($rel) { $rel.ReadLatencyMax } else { $null }
            WriteLatencyMaxMs = if ($rel) { $rel.WriteLatencyMax } else { $null }
            FlushLatencyMaxMs = if ($rel) { $rel.FlushLatencyMax } else { $null }
        }
    }

    $volumes = @(Get-Volume -ErrorAction SilentlyContinue |
        Where-Object { $_.DriveLetter -and $_.DriveType -eq 'Fixed' } |
        Sort-Object DriveLetter |
        ForEach-Object {
            $freePct = if ($_.Size -gt 0) { [math]::Round(($_.SizeRemaining / $_.Size) * 100, 1) } else { 0 }
            [pscustomobject]@{
                DriveLetter  = [string]$_.DriveLetter
                FileSystem   = [string]$_.FileSystem
                HealthStatus = [string]$_.HealthStatus
                SizeGB       = [math]::Round($_.Size / 1GB, 1)
                FreeGB       = [math]::Round($_.SizeRemaining / 1GB, 1)
                FreePct      = $freePct
            }
        })

    $sysDriveLetter = $env:SystemDrive.TrimEnd(':')
    $sysDiskMedia = 'Unknown'
    try {
        $sysPart = Get-Partition -DriveLetter $sysDriveLetter -ErrorAction Stop
        $sysDisk = Get-PhysicalDisk -ErrorAction SilentlyContinue | Where-Object { $_.DeviceId -eq [string]$sysPart.DiskNumber } | Select-Object -First 1
        if ($sysDisk) { $sysDiskMedia = [string]$sysDisk.MediaType }
    } catch { }

    $trimDisabled = Get-FsutilNumericValue -QueryName 'DisableDeleteNotify'
    $disableLastAccess = Get-FsutilNumericValue -QueryName 'DisableLastAccess'
    $disable8dot3 = Get-FsutilNumericValue -QueryName 'disable8dot3'

    $diskPerfSamples = @()
    $topIo = @()
    try {
        $null = Get-CimInstance Win32_PerfFormattedData_PerfDisk_PhysicalDisk -ErrorAction SilentlyContinue
        Start-Sleep -Seconds 2
        $diskPerfSamples = @(Get-CimInstance Win32_PerfFormattedData_PerfDisk_PhysicalDisk -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -ne '_Total' } |
            ForEach-Object {
                [pscustomobject]@{
                    Name        = [string]$_.Name
                    DiskTimePct = [int]$_.PercentDiskTime
                    QueueLen    = [int]$_.CurrentDiskQueueLength
                    ReadMBs     = [math]::Round($_.DiskReadBytesPersec / 1MB, 2)
                    WriteMBs    = [math]::Round($_.DiskWriteBytesPersec / 1MB, 2)
                }
            })
        $topIo = @(Get-CimInstance Win32_PerfFormattedData_PerfProc_Process -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -notin @('_Total', 'Idle') } |
            Sort-Object IODataBytesPersec -Descending |
            Select-Object -First 6 |
            ForEach-Object {
                [pscustomobject]@{
                    Name     = [string]$_.Name
                    PID      = [int]$_.IDProcess
                    ReadMBs  = [math]::Round($_.IOReadBytesPersec / 1MB, 2)
                    WriteMBs = [math]::Round($_.IOWriteBytesPersec / 1MB, 2)
                    TotalMBs = [math]::Round($_.IODataBytesPersec / 1MB, 2)
                }
            })
    } catch { }

    $diskErrorsCount = 0
    $diskErrorSummary = @()
    try {
        $since = (Get-Date).AddDays(-14)
        $ev = @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; StartTime = $since; Level = 1, 2, 3 } -MaxEvents 400 -ErrorAction SilentlyContinue |
            Where-Object {
                $_.ProviderName -match '^(disk|storahci|stornvme|iaStor|amd_sata|amdsata|volmgr|volsnap|WHEA)' -or
                ($_.ProviderName -eq 'Microsoft-Windows-Ntfs' -and $_.Id -in @(55, 98, 130, 140)) -or
                ($_.Id -in @(7, 11, 51, 129, 153, 154, 157) -and $_.ProviderName -match 'disk|stor|nvme|sata|ata')
            })
        $diskErrorsCount = $ev.Count
        if ($ev.Count -gt 0) {
            $diskErrorSummary = @($ev | Group-Object ProviderName, Id | Sort-Object Count -Descending | Select-Object -First 8 | ForEach-Object {
                [pscustomobject]@{ Source = [string]$_.Name; Count = [int]$_.Count }
            })
        }
    } catch { }

    $bench = $null
    if ($IncludeBenchmark) {
        $targetDl = if ([string]::IsNullOrWhiteSpace($BenchDrive)) { $sysDriveLetter } else { $BenchDrive }
        $bench = Invoke-DiskMiniBenchmark -DriveLetter $targetDl -SizeMB 256
    }

    return [pscustomobject]@{
        SysDiskMedia      = $sysDiskMedia
        HasSsd            = $hasSsd
        HasHdd            = $hasHdd
        Disks             = $disks
        Volumes           = $volumes
        TrimDisabled      = $trimDisabled
        DisableLastAccess = $disableLastAccess
        Disable8dot3      = $disable8dot3
        DiskPerfSamples   = $diskPerfSamples
        TopIo             = $topIo
        DiskErrorsCount   = $diskErrorsCount
        DiskErrorSummary  = $diskErrorSummary
        Benchmark         = $bench
    }
}

function Test-PingTarget {
    param(
        [string]$Label,
        [string]$Target,
        [int]$Count = 4
    )
    try {
        $times = @()
        $sent = $Count
        for ($i = 0; $i -lt $Count; $i++) {
            $p = Test-Connection -ComputerName $Target -Count 1 -ErrorAction SilentlyContinue
            if ($p) {
                $ms = if ($p.PSObject.Properties['ResponseTime']) { [double]$p.ResponseTime } elseif ($p.PSObject.Properties['Latency']) { [double]$p.Latency } else { 0 }
                $times += $ms
            }
        }
        $lossPct = [math]::Round((($sent - $times.Count) / $sent) * 100, 0)
        $avgMs = if ($times.Count -gt 0) { [math]::Round(($times | Measure-Object -Average).Average, 1) } else { $null }
        return [pscustomobject]@{ Label = $Label; Target = $Target; AvgMs = $avgMs; LossPct = $lossPct }
    } catch {
        return [pscustomobject]@{ Label = $Label; Target = $Target; AvgMs = $null; LossPct = 100 }
    }
}

function Test-WinPulseNetwork {
    param([switch]$IncludePing)
    $netAdapters = @()
    try {
        $netAdapters = @(Get-NetAdapter -ErrorAction Stop |
            Where-Object { $_.Status -eq 'Up' -and $_.HardwareInterface } |
            ForEach-Object {
                $dnsCfg = Get-DnsClientServerAddress -InterfaceIndex $_.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue
                $dnsList = if ($dnsCfg -and $dnsCfg.ServerAddresses) { (@($dnsCfg.ServerAddresses) -join ', ') } else { 'auto' }
                [pscustomobject]@{
                    Name      = [string]$_.Name
                    Desc      = [string]$_.InterfaceDescription
                    LinkSpeed = [string]$_.LinkSpeed
                    MediaType = [string]$_.PhysicalMediaType
                    Dns       = $dnsList
                }
            })
    } catch { }

    $netThrottling = Get-RegValueOrNull -Path 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile' -Name 'NetworkThrottlingIndex'
    $pingResults = @()
    if ($IncludePing) {
        $gw = $null
        try {
            $route = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | Sort-Object RouteMetric | Select-Object -First 1
            if ($route -and $route.NextHop -and $route.NextHop -ne '0.0.0.0') { $gw = [string]$route.NextHop }
        } catch { }
        if ($gw) { $pingResults += Test-PingTarget -Label 'Шлюз (роутер)' -Target $gw -Count 4 }
        $pingResults += Test-PingTarget -Label 'Cloudflare DNS' -Target '1.1.1.1' -Count 4
        $pingResults += Test-PingTarget -Label 'Google DNS' -Target '8.8.8.8' -Count 4
    }

    return [pscustomobject]@{
        NetAdapters   = $netAdapters
        NetThrottling = $netThrottling
        PingResults   = $pingResults
    }
}

function Test-WinPulseBoot {
    param([switch]$IncludeDismCheck)
    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    $bootStats = @()
    $bootBottlenecks = @()
    try {
        $bEv = @(Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-Diagnostics-Performance/Operational'; Id = 100 } -MaxEvents 4 -ErrorAction Stop)
        foreach ($e in $bEv) {
            [xml]$x = $e.ToXml()
            $d = @{}
            foreach ($n in $x.Event.EventData.Data) { $d[$n.Name] = $n.'#text' }
            $bootStats += [pscustomobject]@{
                Time    = $e.TimeCreated.ToString('dd.MM HH:mm')
                BootSec = [math]::Round([double]$d['BootTime'] / 1000, 1)
                MainSec = [math]::Round([double]$d['MainPathBootTime'] / 1000, 1)
                PostSec = [math]::Round([double]$d['BootPostBootTime'] / 1000, 1)
            }
        }
        $bbEv = @(Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-Diagnostics-Performance/Operational'; Id = 101..110 } -MaxEvents 8 -ErrorAction SilentlyContinue)
        foreach ($e in $bbEv) {
            [xml]$x = $e.ToXml()
            $d = @{}
            foreach ($n in $x.Event.EventData.Data) { $d[$n.Name] = $n.'#text' }
            $bootBottlenecks += [pscustomobject]@{
                Name    = [string]$d['Name']
                TotalMs = [int64]$d['TotalTime']
                DegMs   = [int64]$d['DegradationTime']
            }
        }
    } catch { }

    $services = @()
    foreach ($sn in @('SysMain', 'WSearch', 'DiagTrack', 'WerSvc', 'WinDefend', 'wuauserv', 'BITS')) {
        $svc = Get-Service -Name $sn -ErrorAction SilentlyContinue
        if ($svc) {
            $services += [pscustomobject]@{
                Name      = [string]$svc.Name
                Status    = [string]$svc.Status
                StartType = [string]$svc.StartType
            }
        }
    }

    $dismStatus = 'Не проверялось'
    $dismRepairable = $false
    if ($IncludeDismCheck -and $isAdmin) {
        try {
            $dismOut = (DISM /Online /Cleanup-Image /CheckHealth 2>&1 | Out-String)
            if ($dismOut -match 'repairable|восстановлени') {
                $dismStatus = 'Требуется восстановление'
                $dismRepairable = $true
            } elseif ($dismOut -match 'No component store corruption|не обнаружен') {
                $dismStatus = 'В норме'
            } else {
                $dismStatus = 'См. вывод DISM'
            }
        } catch {
            $dismStatus = "Ошибка: $($_.Exception.Message)"
        }
    }

    return [pscustomobject]@{
        BootStats       = $bootStats
        BootBottlenecks = $bootBottlenecks
        Services        = $services
        DismStatus      = $dismStatus
        DismRepairable  = $dismRepairable
    }
}

function Invoke-WinPulseDiagnostics {
    param(
        [switch]$IncludeDismCheck,
        [switch]$Quiet
    )
    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    $os = Get-CimInstance Win32_OperatingSystem
    $board = Get-CimInstance Win32_BaseBoard -ErrorAction SilentlyContinue | Select-Object -First 1
    $bios = Get-CimInstance Win32_BIOS -ErrorAction SilentlyContinue | Select-Object -First 1
    $battery = Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue | Select-Object -First 1
    $uptime = (Get-Date) - $os.LastBootUpTime
    $pendingRebootReasons = @(Test-PendingReboot)

    $boardMan = if ($board -and -not [string]::IsNullOrWhiteSpace([string]$board.Manufacturer)) { ([string]$board.Manufacturer).Trim() } else { '' }
    $boardProd = if ($board -and -not [string]::IsNullOrWhiteSpace([string]$board.Product)) { ([string]$board.Product).Trim() } else { '' }
    $boardInfo = [pscustomobject]@{
        Manufacturer = if ($boardMan) { $boardMan } else { 'n/a' }
        Product      = if ($boardProd) { $boardProd } else { '' }
        BiosVersion  = if ($bios) { ([string]$bios.SMBIOSBIOSVersion).Trim() } else { 'n/a' }
        BiosDate     = if ($bios -and $bios.ReleaseDate) { ([datetime]$bios.ReleaseDate).ToString('yyyy-MM-dd') } else { 'n/a' }
        IsLaptop     = ($null -ne $battery)
        BatteryPct   = if ($battery -and $null -ne $battery.EstimatedChargeRemaining) { [int]$battery.EstimatedChargeRemaining } else { $null }
    }

    if (-not $Quiet) { Write-Host '  [1/6] Процессор (CPU) и нагрузка...' -ForegroundColor DarkGray }
    $cpuRes = Test-WinPulseCpu

    if (-not $Quiet) { Write-Host '  [2/6] Видеокарта (GPU), драйвер, частота и кэш шейдеров...' -ForegroundColor DarkGray }
    $gpuRes = Test-WinPulseGpu

    if (-not $Quiet) { Write-Host '  [3/6] Оперативная память (планки, XMP, каналы, подкачка)...' -ForegroundColor DarkGray }
    $ramRes = Test-WinPulseRam

    if (-not $Quiet) { Write-Host '  [4/6] Диски, SMART, задержки, TRIM и активность (2 сек)...' -ForegroundColor DarkGray }
    $diskRes = Test-WinPulseDisk

    if (-not $Quiet) { Write-Host '  [5/6] Сеть, питание, автозагрузка, Defender и мусор...' -ForegroundColor DarkGray }
    $netRes = Test-WinPulseNetwork
    $bootRes = Test-WinPulseBoot -IncludeDismCheck:$IncludeDismCheck

    $fastStartup = Get-RegValueOrNull -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' -Name 'HiberbootEnabled'
    $hibernateEnabled = Get-HibernateEnabled
    $hiberSizeGB = 0
    $hibPath = Join-Path $env:SystemDrive 'hiberfil.sys'
    if (Test-Path -LiteralPath $hibPath -ErrorAction SilentlyContinue) {
        $hibItem = Get-Item -LiteralPath $hibPath -Force -ErrorAction SilentlyContinue
        if ($hibItem) { $hiberSizeGB = [math]::Round($hibItem.Length / 1GB, 2) }
    }
    $powerSchemeLine = ''
    try { $powerSchemeLine = ((powercfg /getactivescheme 2>&1) | Out-String).Trim() } catch { }
    $powerSchemeGuid = Get-PowerSchemeGuid
    $diskIdleAc = Get-PowerCfgIndex -SubGroup 'SUB_DISK' -Setting 'DISKIDLE'
    $aspmAc = Get-PowerCfgIndex -SubGroup 'SUB_PCIEXPRESS' -Setting 'ASPM'
    $startupEntries = @(Get-StartupRunEntries)
    $edgeBoost = Get-RegValueOrNull -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' -Name 'StartupBoostEnabled'
    $edgeBg = Get-RegValueOrNull -Path 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' -Name 'BackgroundModeEnabled'
    $edgeRun = @($startupEntries | Where-Object { $_.Name -like 'MicrosoftEdgeAutoLaunch*' })
    $gameDvr = Get-RegValueOrNull -Path 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\GameDVR' -Name 'AppCaptureEnabled'
    $bgAppsDisabled = Get-RegValueOrNull -Path 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' -Name 'GlobalUserDisabled'

    $defenderCpu = $null
    $defenderRealtime = $null
    try {
        $mp = Get-MpComputerStatus -ErrorAction Stop
        $defenderRealtime = [bool]$mp.RealTimeProtectionEnabled
        $defenderCpu = [int](Get-MpPreference -ErrorAction Stop).ScanAvgCPULoadFactor
    } catch { }
    $pendingNgen = $null -ne (Get-Process -Name 'mscorsvw' -ErrorAction SilentlyContinue)

    if (-not $Quiet) { Write-Host '  [6/6] Анализ временных файлов и формирование советов...' -ForegroundColor DarkGray }
    $tempUserBytes = Get-FolderSizeBytes -Path $env:TEMP
    $tempWinBytes  = Get-FolderSizeBytes -Path 'C:\Windows\Temp'
    $wuDlBytes     = Get-FolderSizeBytes -Path 'C:\Windows\SoftwareDistribution\Download'
    $winOldBytes   = Get-FolderSizeBytes -Path 'C:\Windows.old'
    $werBytes      = (Get-FolderSizeBytes -Path 'C:\ProgramData\Microsoft\Windows\WER\ReportArchive') + (Get-FolderSizeBytes -Path 'C:\Windows\Minidump')
    $totalJunkMB   = [math]::Round(($tempUserBytes + $tempWinBytes + $wuDlBytes) / 1MB, 1)

    # Build Findings & Actionable Advice
    $findings = New-Object System.Collections.Generic.List[object]
    function Add-Finding([string]$Severity, [string]$Area, [string]$Message, [string[]]$FixIds) {
        $findings.Add([pscustomobject]@{ Severity = $Severity; Area = $Area; Message = $Message; FixIds = @($FixIds) })
    }

    if ($pendingRebootReasons.Count -gt 0) {
        Add-Finding 'WARN' 'Система' "Ожидается перезагрузка Windows ($($pendingRebootReasons -join ', ')) — обновления и драйверы не завершены." @()
    } elseif ($uptime.TotalHours -ge 72) {
        Add-Finding 'INFO' 'Система' "ПК не перезагружался $([math]::Round($uptime.TotalHours / 24, 1)) дн. — перезагрузка часто снимает утечки ОЗУ и лаги." @()
    }

    # CPU
    if ($cpuRes.CPU.LoadPct -ge 85) {
        $cpuTop = ($cpuRes.TopCpu | Select-Object -First 1)
        $extra = if ($cpuTop) { " Лидер: $($cpuTop.Name) ($($cpuTop.CpuPct)%)." } else { '' }
        Add-Finding 'WARN' 'CPU' "Высокая загрузка процессора прямо сейчас: $($cpuRes.CPU.LoadPct)%.$extra" @('P4', 'P8')
    }
    if ($cpuRes.CPU.BaseMHz -gt 0 -and $cpuRes.CPU.CurrentMHz -gt 0 -and $cpuRes.CPU.CurrentMHz -lt ($cpuRes.CPU.BaseMHz * 0.55) -and $cpuRes.CPU.LoadPct -ge 30) {
        Add-Finding 'WARN' 'CPU' "Частота CPU просела ($($cpuRes.CPU.CurrentMHz) из $($cpuRes.CPU.BaseMHz) МГц при нагрузке $($cpuRes.CPU.LoadPct)%) — возможен перегрев или троттлинг." @('P1')
    }
    if ($cpuRes.Win32Priority -ne 0x26) {
        Add-Finding 'INFO' 'CPU' 'Планировщик CPU в стандартном режиме (можно ускорить приоритет активного окна/игры через Win32PrioritySeparation=0x26).' @('P8')
    }
    if (-not $boardInfo.IsLaptop -and $cpuRes.PowerThrottlingOff -ne 1) {
        Add-Finding 'INFO' 'CPU' 'На настольном ПК активен Power Throttling — можно отключить для стабильных частот в играх и задачах.' @('P9')
    }
    if ($bgAppsDisabled -ne 1) {
        Add-Finding 'INFO' 'Система' 'Разрешена фоновая работа UWP-приложений из Store (лишняя нагрузка на CPU и ОЗУ).' @('P10')
    }

    # GPU
    foreach ($g in $gpuRes.GPUs) {
        if ($g.IsBasicAdapter) {
            Add-Finding 'CRIT' 'GPU' "Используется базовый драйвер Windows ($($g.Name)) — установите официальный драйвер NVIDIA/AMD/Intel!" @()
        } elseif ($null -ne $g.DriverAgeDays -and $g.DriverAgeDays -ge 540) {
            Add-Finding 'INFO' 'GPU' "$($g.Name): драйверу $([math]::Round($g.DriverAgeDays / 30)) мес. ($($g.DriverDate)) — проверьте обновление." @()
        }
        if ($g.VramGB -ge 4 -and $null -ne $g.RefreshHz -and $g.RefreshHz -eq 60 -and -not $boardInfo.IsLaptop) {
            Add-Finding 'INFO' 'GPU' "$($g.Name): активна частота 60 Гц ($($g.Resolution)). Если монитор 120/144+ Гц, переключите в Параметрах экрана." @()
        }
    }
    if ($gpuRes.HagsRaw -ne 2 -and @($gpuRes.GPUs | Where-Object { $_.VramGB -ge 4 -and -not $_.IsBasicAdapter }).Count -gt 0) {
        Add-Finding 'INFO' 'GPU' "Аппаратное планирование GPU (HAGS) сейчас '$($gpuRes.HagsStatus)' — можно протестировать включение в играх." @('G1')
    }
    if ($gpuRes.GameBar -ne 0) {
        Add-Finding 'INFO' 'GPU' 'Xbox Game Bar активен — отключение оверлея снижает лишнюю нагрузку в играх.' @('G2')
    }
    if ($gpuRes.ShaderMB -ge 300) {
        Add-Finding 'INFO' 'GPU' "Кэш шейдеров GPU (DirectX/NVIDIA/AMD) занимает $($gpuRes.ShaderMB) МБ — очистка помогает от старых статтеров." @('G3')
    }

    # RAM
    if ($ramRes.RamTotalSlots -ge 2 -and $ramRes.RamSticks.Count -eq 1) {
        Add-Finding 'WARN' 'ОЗУ' "1 планка ОЗУ (одноканал, 1/$($ramRes.RamTotalSlots) слотов) — вторая такая же планка заметно ускорит ПК и игры." @()
    }
    $slowStick = @($ramRes.RamSticks | Where-Object {
        ($_.ActualMHz -gt 0 -and $_.RatedMHz -gt 0 -and $_.ActualMHz -lt $_.RatedMHz) -or
        ($_.Type -eq 'DDR4' -and $_.ActualMHz -gt 0 -and $_.ActualMHz -le 2400) -or
        ($_.Type -eq 'DDR5' -and $_.ActualMHz -gt 0 -and $_.ActualMHz -le 4800)
    } | Select-Object -First 1)
    if ($slowStick.Count -gt 0) {
        $st = $slowStick[0]
        Add-Finding 'INFO' 'ОЗУ' "Память $($st.Type) работает на $($st.ActualMHz) МГц — проверьте профиль XMP/DOCP/EXPO в BIOS." @()
    }
    if ($ramRes.UsedRamPct -ge 80) {
        $topR = ($ramRes.TopRam | Select-Object -First 3 | ForEach-Object { "$($_.Name) ($($_.RAM_MB) МБ)" }) -join ', '
        Add-Finding 'WARN' 'ОЗУ' "Занято $($ramRes.UsedRamPct)% ОЗУ (свободно $($ramRes.FreeRamGB) из $($ramRes.TotalRamGB) ГБ). Топ: $topR. Можно включить фоновый MemGuard!" @('R3', 'R4', 'R5')
    }
    foreach ($pf in $ramRes.Pagefiles) {
        if ($pf.TempPageFile) {
            Add-Finding 'WARN' 'ОЗУ' 'Используется временный файл подкачки — проверьте настройки виртуальной памяти.' @('R2')
        } elseif ($pf.AllocatedMB -gt 0 -and $pf.PeakUsageMB / $pf.AllocatedMB -ge 0.85) {
            Add-Finding 'WARN' 'ОЗУ' "Пик файла подкачки ($($pf.PeakUsageMB) МБ) близок к выделенному размеру ($($pf.AllocatedMB) МБ)." @('R2')
        }
    }

    # Disk
    foreach ($d in $diskRes.Disks) {
        if ($d.HealthStatus -ne 'Healthy') {
            Add-Finding 'CRIT' 'Диск' "$($d.FriendlyName): статус здоровья '$($d.HealthStatus)' — срочно сделайте бэкап данных!" @()
        }
        if ($d.MediaType -eq 'SSD') {
            if ($null -ne $d.Temperature -and $d.Temperature -ge 50) {
                $sev = if ($d.Temperature -ge 65) { 'CRIT' } else { 'WARN' }
                Add-Finding $sev 'Диск' "$($d.FriendlyName) (SSD): температура $($d.Temperature) C — проверьте обдув и пыль." @()
            }
            if (($null -ne $d.ReadLatencyMaxMs -and $d.ReadLatencyMaxMs -ge 2000) -or ($null -ne $d.WriteLatencyMaxMs -and $d.WriteLatencyMaxMs -ge 2000)) {
                Add-Finding 'WARN' 'Диск' "$($d.FriendlyName) (SSD): высокие пиковые задержки (R=$($d.ReadLatencyMaxMs) / W=$($d.WriteLatencyMaxMs) / F=$($d.FlushLatencyMaxMs) мс)." @('D1', 'D2', 'D3', 'D9')
            }
        }
    }
    if ($diskRes.SysDiskMedia -eq 'HDD') {
        Add-Finding 'CRIT' 'Диск' 'Windows на обычном HDD — перенос на SSD ускорит загрузку и отклик в 5–10 раз.' @()
    }
    foreach ($v in $diskRes.Volumes) {
        if ($v.FreePct -lt 15) {
            $sev = if ($v.FreePct -lt 8) { 'CRIT' } else { 'WARN' }
            Add-Finding $sev 'Место' "Диск $($v.DriveLetter): свободно $($v.FreeGB) ГБ ($($v.FreePct)%). Для SSD держите от 15–20% свободными." @('D8', 'D6')
        }
    }
    if ($diskRes.DiskErrorsCount -gt 0) {
        $topErr = ($diskRes.DiskErrorSummary | Select-Object -First 2 | ForEach-Object { "$($_.Source) x$($_.Count)" }) -join ', '
        Add-Finding 'CRIT' 'Диск' "За 14 дней найдено $($diskRes.DiskErrorsCount) ошибок диска/контроллера ($topErr). Проверьте SATA-кабель и SMART." @()
    }
    if ($diskRes.HasSsd -and $diskRes.TrimDisabled -ne 0) {
        Add-Finding 'WARN' 'SSD' "TRIM отключён (DisableDeleteNotify=$($diskRes.TrimDisabled))." @('D1')
    }
    if ($diskRes.HasSsd -and $diskRes.DisableLastAccess -ne 1) {
        Add-Finding 'INFO' 'SSD' "Обновление LastAccess включено ($($diskRes.DisableLastAccess)) — лишние записи на SSD." @('D2')
    }
    if ($null -ne $diskRes.Disable8dot3 -and $diskRes.Disable8dot3 -ne 1) {
        Add-Finding 'INFO' 'SSD' "Генерация устаревших коротких имён 8.3 включена ($($diskRes.Disable8dot3)) — лишняя работа NTFS." @('D9')
    }
    foreach ($dp in $diskRes.DiskPerfSamples) {
        if ($dp.DiskTimePct -ge 85) {
            $ioCulprit = ($diskRes.TopIo | Where-Object { $_.TotalMBs -gt 1 } | Select-Object -First 1)
            $extra = if ($ioCulprit) { " Лидер I/O: $($ioCulprit.Name) ($($ioCulprit.TotalMBs) МБ/с)." } else { '' }
            Add-Finding 'WARN' 'Нагрузка' "Диск $($dp.Name) сейчас загружен на $($dp.DiskTimePct)% (очередь=$($dp.QueueLen), R=$($dp.ReadMBs) / W=$($dp.WriteMBs) МБ/с).$extra" @()
        }
    }

    # Network
    foreach ($na in $netRes.NetAdapters) {
        if ($na.LinkSpeed -eq '100 Mbps' -and $na.MediaType -match '802\.3|Ethernet') {
            Add-Finding 'INFO' 'Сеть' "$($na.Name): Ethernet работает на 100 Мбит/с — проверьте кабель/роутер, если тариф выше." @()
        }
    }
    if ($netRes.NetThrottling -ne -1 -and $netRes.NetThrottling -ne 4294967295) {
        Add-Finding 'INFO' 'Сеть' 'Активен лимит мультимедиа-сети Windows (NetworkThrottlingIndex) — можно снять для меньшего пинга.' @('N2')
    }

    # Services & Power
    $sysMain = $bootRes.Services | Where-Object { $_.Name -eq 'SysMain' }
    if ($diskRes.SysDiskMedia -eq 'SSD' -and $sysMain -and $sysMain.StartType -ne 'Disabled') {
        Add-Finding 'INFO' 'Службы' 'SysMain (Superfetch) работает на системном SSD — может вызывать скачки I/O.' @('D3')
    }
    $diagTrack = $bootRes.Services | Where-Object { $_.Name -eq 'DiagTrack' }
    if ($diagTrack -and $diagTrack.StartType -ne 'Disabled') {
        Add-Finding 'INFO' 'Службы' 'Служба телеметрии DiagTrack активна.' @('P3')
    }
    if ($fastStartup -eq 1) {
        Add-Finding 'INFO' 'Загрузка' 'Включён «Быстрый запуск» (HiberbootEnabled=1) — иногда затягивает старт и оставляет залипания.' @('D5')
    }
    if ($hibernateEnabled -and $hiberSizeGB -gt 1) {
        Add-Finding 'INFO' 'Место' "hiberfil.sys занимает $hiberSizeGB ГБ на $env:SystemDrive." @('D6')
    }
    if ($diskRes.HasHdd -and $null -ne $diskIdleAc -and $diskIdleAc -gt 0) {
        Add-Finding 'INFO' 'HDD' "Включено засыпание HDD через $diskIdleAc сек." @('D4')
    }
    if ($null -ne $aspmAc -and $aspmAc -gt 0) {
        Add-Finding 'INFO' 'Питание' "PCIe ASPM включён ($aspmAc) — отключение помогает от микрофризов." @('P2')
    }
    if ($powerSchemeGuid -and $powerSchemeGuid -ne '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c') {
        if ($boardInfo.IsLaptop) {
            Add-Finding 'INFO' 'Питание' 'Активна сбалансированная/эконом схема питания (для ноутбука от батареи ок; для игр от сети — P1).' @()
        } else {
            Add-Finding 'INFO' 'Питание' 'Активна не «Высокая производительность».' @('P1')
        }
    }

    # Startup / Edge / GameDVR / Defender
    if ($edgeRun.Count -gt 0 -or $edgeBoost -ne 0 -or $edgeBg -ne 0) {
        Add-Finding 'INFO' 'Автозагрузка' 'Edge Startup Boost / фоновый режим / автозапуск активны.' @('R4')
    }
    if ($startupEntries.Count -ge 5) {
        Add-Finding 'INFO' 'Автозагрузка' "В автозагрузке $($startupEntries.Count) элементов." @('R5')
    }
    if ($null -eq $gameDvr -or $gameDvr -ne 0) {
        Add-Finding 'INFO' 'Система' 'Фоновая запись Game DVR включена.' @('P6')
    }
    if ($null -ne $defenderCpu -and $defenderCpu -gt 25) {
        Add-Finding 'INFO' 'Defender' "Лимит нагрузки фоновой проверки Defender: $defenderCpu%." @('P4')
    }
    if ($null -ne $defenderRealtime -and -not $defenderRealtime) {
        Add-Finding 'WARN' 'Защита' 'Защита Microsoft Defender в реальном времени выключена.' @()
    }

    # Junk
    if ($winOldBytes -gt 1GB) {
        Add-Finding 'INFO' 'Мусор' "C:\Windows.old занимает $([math]::Round($winOldBytes / 1GB, 1)) ГБ — при ненадобности удалите через «Очистку диска»." @()
    }
    if ($werBytes -gt 100MB) {
        Add-Finding 'INFO' 'Мусор' "Отчёты о сбоях и минидампы (WER/Minidump): $([math]::Round($werBytes / 1MB, 1)) МБ." @('D10')
    }
    if ($totalJunkMB -ge 500) {
        Add-Finding 'WARN' 'Мусор' "Накопилось $([math]::Round($totalJunkMB / 1024, 2)) ГБ временных файлов и кэша обновлений." @('D8')
    } elseif ($totalJunkMB -ge 100) {
        Add-Finding 'INFO' 'Мусор' "Временные файлы и кэш обновлений: $totalJunkMB МБ." @('D8')
    }

    # Boot & .NET & DISM
    if ($bootRes.BootStats.Count -gt 0) {
        $latest = $bootRes.BootStats[0]
        if ($latest.BootSec -ge 60) {
            $culprit = ($bootRes.BootBottlenecks | Sort-Object TotalMs -Descending | Select-Object -First 1)
            $extra = if ($culprit) { " Заметный процесс: $($culprit.Name) ($([math]::Round($culprit.TotalMs/1000,1)) сек)." } else { '' }
            Add-Finding 'WARN' 'Загрузка' "Последняя загрузка заняла $($latest.BootSec) сек (до стола $($latest.MainSec) с, после $($latest.PostSec) с).$extra" @('D5', 'R4', 'R5', 'P7')
        }
    }
    if ($pendingNgen) {
        Add-Finding 'INFO' 'Загрузка' 'Активен mscorsvw.exe (.NET) — можно сразу завершить очередь.' @('P7')
    }
    if ($bootRes.DismRepairable) {
        Add-Finding 'CRIT' 'Система' 'Хранилище компонентов Windows (WinSxS) повреждено — нужен DISM /RestoreHealth + sfc.' @('S2')
    }

    if ($findings.Count -eq 0) {
        Add-Finding 'OK' 'Система' 'Явных проблем не найдено — система в отличном состоянии.' @()
    }

    $score = 100
    foreach ($f in $findings) {
        switch ($f.Severity) {
            'CRIT' { $score -= 20 }
            'WARN' { $score -= 8 }
            'INFO' { $score -= 2 }
        }
    }
    $score = [math]::Max(5, [math]::Min(100, $score))

    $autoSafePool = @('D1', 'D2', 'D3', 'D4', 'D5', 'D7', 'D8', 'D9', 'D10', 'R4', 'P1', 'P2', 'P3', 'P4', 'P5', 'P6', 'P7', 'P8', 'P9', 'P10', 'G2', 'G3', 'N2')
    $allSuggestedIds = @($findings | ForEach-Object { $_.FixIds } | Where-Object { $_ } | Select-Object -Unique)
    $recommendedAutoIds = @($allSuggestedIds | Where-Object { $autoSafePool -contains $_ })

    return [pscustomobject]@{
        Timestamp            = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
        IsAdmin              = $isAdmin
        HealthScore          = $score
        OS                   = "$($os.Caption) (Build $($os.BuildNumber))"
        UptimeHours          = [math]::Round($uptime.TotalHours, 1)
        PendingRebootReasons = $pendingRebootReasons
        Board                = $boardInfo
        CPU                  = $cpuRes.CPU
        TopCpu               = $cpuRes.TopCpu
        GPUs                 = $gpuRes.GPUs
        HagsStatus           = $gpuRes.HagsStatus
        ShaderMB             = $gpuRes.ShaderMB
        TotalRamGB           = $ramRes.TotalRamGB
        FreeRamGB            = $ramRes.FreeRamGB
        UsedRamPct           = $ramRes.UsedRamPct
        RamTotalSlots        = $ramRes.RamTotalSlots
        RamSticks            = $ramRes.RamSticks
        MemoryCompression    = $ramRes.MemoryCompression
        AutoPagefile         = $ramRes.AutoPagefile
        Pagefiles            = $ramRes.Pagefiles
        TopRam               = $ramRes.TopRam
        SysDiskMedia         = $diskRes.SysDiskMedia
        HasSsd               = $diskRes.HasSsd
        HasHdd               = $diskRes.HasHdd
        Disks                = $diskRes.Disks
        Volumes              = $diskRes.Volumes
        TrimDisabled         = $diskRes.TrimDisabled
        DisableLastAccess    = $diskRes.DisableLastAccess
        Disable8dot3         = $diskRes.Disable8dot3
        DiskPerfSamples      = $diskRes.DiskPerfSamples
        TopIo                = $diskRes.TopIo
        NetAdapters          = $netRes.NetAdapters
        Services             = $bootRes.Services
        PowerSchemeLine      = $powerSchemeLine
        PowerSchemeGuid      = $powerSchemeGuid
        DiskIdleAc           = $diskIdleAc
        AspmAc               = $aspmAc
        FastStartup          = $fastStartup
        HibernateEnabled     = $hibernateEnabled
        HiberSizeGB          = $hiberSizeGB
        StartupEntries       = $startupEntries
        DefenderRealtime     = $defenderRealtime
        DefenderCpu          = $defenderCpu
        DiskErrorsCount      = $diskRes.DiskErrorsCount
        DiskErrorSummary     = $diskRes.DiskErrorSummary
        BootStats            = $bootRes.BootStats
        BootBottlenecks      = $bootRes.BootBottlenecks
        TempUserMB           = [math]::Round($tempUserBytes / 1MB, 1)
        TempWinMB            = [math]::Round($tempWinBytes / 1MB, 1)
        WuDownloadMB         = [math]::Round($wuDlBytes / 1MB, 1)
        WerMB                = [math]::Round($werBytes / 1MB, 1)
        WinOldGB             = [math]::Round($winOldBytes / 1GB, 2)
        TotalJunkMB          = $totalJunkMB
        DismStatus           = $bootRes.DismStatus
        Findings             = @($findings.ToArray())
        SuggestedIds         = $allSuggestedIds
        RecommendedIds       = $recommendedAutoIds
    }
}

function Export-WinPulseReport {
    param(
        $Diag,
        [string]$RootDir
    )
    $repDir = Join-Path $RootDir 'reports'
    if (-not (Test-Path -LiteralPath $repDir)) {
        New-Item -ItemType Directory -Path $repDir -Force | Out-Null
    }
    $path = Join-Path $repDir "report_$(Get-Date -Format 'yyyyMMdd_HHmmss').txt"
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine("=== WinPulse v1.2 Diagnostic Report ($($Diag.Timestamp)) ===")
    [void]$sb.AppendLine("Score: $($Diag.HealthScore)/100 | Admin: $($Diag.IsAdmin) | OS: $($Diag.OS)")
    [void]$sb.AppendLine("Board: $($Diag.Board.Manufacturer) $($Diag.Board.Product) | BIOS: $($Diag.Board.BiosVersion) ($($Diag.Board.BiosDate)) | Laptop: $($Diag.Board.IsLaptop)")
    [void]$sb.AppendLine("CPU: $($Diag.CPU.Name) | $($Diag.CPU.Cores)C/$($Diag.CPU.Threads)T | $($Diag.CPU.CurrentMHz)/$($Diag.CPU.BaseMHz) MHz | Load: $($Diag.CPU.LoadPct)% | L3: $($Diag.CPU.L3CacheMB) MB | Virt: $($Diag.CPU.Virtualization)")
    [void]$sb.AppendLine("RAM: $($Diag.FreeRamGB) GB free / $($Diag.TotalRamGB) GB total ($($Diag.UsedRamPct)% used) | Slots: $($Diag.RamSticks.Count)/$($Diag.RamTotalSlots) | Compression: $($Diag.MemoryCompression)")
    [void]$sb.AppendLine("Uptime: $($Diag.UptimeHours) h | PendingReboot: $($Diag.PendingRebootReasons -join ',') | System disk: $($Diag.SysDiskMedia)")
    [void]$sb.AppendLine("HAGS: $($Diag.HagsStatus) | ShaderCache: $($Diag.ShaderMB) MB | FastStartup: $($Diag.FastStartup) | Hibernate: $($Diag.HibernateEnabled) ($($Diag.HiberSizeGB) GB)")
    [void]$sb.AppendLine("TRIM: $($Diag.TrimDisabled) | LastAccess: $($Diag.DisableLastAccess) | 8dot3: $($Diag.Disable8dot3)")
    [void]$sb.AppendLine("Power: $($Diag.PowerSchemeLine) | DiskIdleAC: $($Diag.DiskIdleAc)s | ASPM: $($Diag.AspmAc)")
    [void]$sb.AppendLine("Defender: Realtime=$($Diag.DefenderRealtime) | ScanAvgCPULoadFactor=$($Diag.DefenderCpu)")
    [void]$sb.AppendLine("Junk: Total=$($Diag.TotalJunkMB) MB (UserTemp=$($Diag.TempUserMB), WinTemp=$($Diag.TempWinMB), WU=$($Diag.WuDownloadMB)) | WER/Dump=$($Diag.WerMB) MB | Windows.old=$($Diag.WinOldGB) GB")
    [void]$sb.AppendLine("DISM CheckHealth: $($Diag.DismStatus)")
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("--- GPUS ---")
    [void]$sb.AppendLine((($Diag.GPUs | Format-Table -AutoSize | Out-String -Width 220).Trim()))
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("--- RAM MODULES ---")
    [void]$sb.AppendLine((($Diag.RamSticks | Format-Table -AutoSize | Out-String -Width 180).Trim()))
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("--- DISKS ---")
    [void]$sb.AppendLine((($Diag.Disks | Format-Table -AutoSize | Out-String -Width 220).Trim()))
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("--- VOLUMES ---")
    [void]$sb.AppendLine((($Diag.Volumes | Format-Table -AutoSize | Out-String -Width 180).Trim()))
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("--- LIVE DISK IO ---")
    [void]$sb.AppendLine((($Diag.DiskPerfSamples | Format-Table -AutoSize | Out-String -Width 180).Trim()))
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("--- TOP CPU ---")
    [void]$sb.AppendLine((($Diag.TopCpu | Format-Table -AutoSize | Out-String -Width 180).Trim()))
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("--- TOP IO ---")
    [void]$sb.AppendLine((($Diag.TopIo | Format-Table -AutoSize | Out-String -Width 180).Trim()))
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("--- TOP RAM ---")
    [void]$sb.AppendLine((($Diag.TopRam | Format-Table -AutoSize | Out-String -Width 180).Trim()))
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("--- NETWORK ---")
    if ($Diag.NetAdapters.Count -gt 0) {
        [void]$sb.AppendLine((($Diag.NetAdapters | Format-Table -AutoSize | Out-String -Width 180).Trim()))
    } else { [void]$sb.AppendLine("(none)") }
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("--- BOOT STATS ---")
    if ($Diag.BootStats.Count -gt 0) {
        [void]$sb.AppendLine((($Diag.BootStats | Format-Table -AutoSize | Out-String -Width 180).Trim()))
    } else { [void]$sb.AppendLine("(unavailable)") }
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("--- FINDINGS & ADVICE ---")
    foreach ($f in $Diag.Findings) {
        $fixTxt = if ($f.FixIds.Count -gt 0) { " [Fix: $($f.FixIds -join ', ')]" } else { '' }
        [void]$sb.AppendLine("[$($f.Severity)] [$($f.Area)] $($f.Message)$fixTxt")
    }
    [System.IO.File]::WriteAllText($path, $sb.ToString(), (New-Object System.Text.UTF8Encoding($true)))
    return $path
}
