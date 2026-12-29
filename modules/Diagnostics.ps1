# WinPulse - System Diagnostics & Bottleneck Analyzer Module (v1.1)
# Strictly read-only. Covers CPU, GPU, RAM (hardware + usage), Storage/SMART,
# Motherboard/BIOS, Network, Boot times, Services, Power, Defender, and Junk.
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
    # Win32_VideoController.AdapterRAM overflows at 4 GB; read 64-bit value from registry class key first.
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
    $pfRename = Get-RegValueOrNull -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' -Name 'PendingFileRenameOperations'
    if ($null -ne $pfRename) {
        # Note: FileRename alone is often created by browser/app updaters and does not require urgent reboot
    }
    return @($reasons)
}

function Invoke-WinPulseDiagnostics {
    param(
        [switch]$IncludeDismCheck,
        [switch]$Quiet
    )
    if (-not $Quiet) { Write-Host '  [1/7] Система, материнская плата, BIOS и CPU...' -ForegroundColor DarkGray }

    $isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    $os = Get-CimInstance Win32_OperatingSystem
    $cs = Get-CimInstance Win32_ComputerSystem
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
    $board = Get-CimInstance Win32_BaseBoard -ErrorAction SilentlyContinue | Select-Object -First 1
    $bios = Get-CimInstance Win32_BIOS -ErrorAction SilentlyContinue | Select-Object -First 1
    $battery = Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue | Select-Object -First 1

    $uptime = (Get-Date) - $os.LastBootUpTime
    $pendingRebootReasons = @(Test-PendingReboot)

    $cpuInfo = [pscustomobject]@{
        Name           = ([string]$cpu.Name).Trim()
        Cores          = [int]$cpu.NumberOfCores
        Threads        = [int]$cpu.NumberOfLogicalProcessors
        BaseMHz        = [int]$cpu.MaxClockSpeed
        CurrentMHz     = [int]$cpu.CurrentClockSpeed
        LoadPct        = if ($null -ne $cpu.LoadPercentage) { [int]$cpu.LoadPercentage } else { 0 }
        L3CacheMB      = if ($null -ne $cpu.L3CacheSize -and [int]$cpu.L3CacheSize -gt 0) { [math]::Round([int]$cpu.L3CacheSize / 1024, 1) } else { 0 }
        Virtualization = [bool]$cpu.VirtualizationFirmwareEnabled
    }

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

    if (-not $Quiet) { Write-Host '  [2/7] Видеокарта (GPU), драйвер, частота экрана и HAGS...' -ForegroundColor DarkGray }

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

    if (-not $Quiet) { Write-Host '  [3/7] Оперативная память (планки, XMP, каналы, файл подкачки)...' -ForegroundColor DarkGray }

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
    $autoPagefile = [bool]$cs.AutomaticManagedPagefile

    $topRam = @(Get-Process -ErrorAction SilentlyContinue |
        Sort-Object WorkingSet64 -Descending |
        Select-Object -First 6 |
        ForEach-Object {
            [pscustomobject]@{
                Name   = $_.ProcessName
                Id     = $_.Id
                RAM_MB = [math]::Round($_.WorkingSet64 / 1MB, 1)
            }
        })

    if (-not $Quiet) { Write-Host '  [4/7] Диски, SMART, задержки, свободное место и TRIM...' -ForegroundColor DarkGray }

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

    $trimDisabled = Get-FsutilNumericValue -QueryName 'DisableDeleteNotify'
    $disableLastAccess = Get-FsutilNumericValue -QueryName 'DisableLastAccess'

    $sysDriveLetter = ($env:SystemDrive.TrimEnd(':'))
    $sysDiskMedia = 'Unknown'
    try {
        $sysPart = Get-Partition -DriveLetter $sysDriveLetter -ErrorAction Stop
        $sysDisk = Get-PhysicalDisk -ErrorAction SilentlyContinue | Where-Object { $_.DeviceId -eq [string]$sysPart.DiskNumber } | Select-Object -First 1
        if ($sysDisk) { $sysDiskMedia = [string]$sysDisk.MediaType }
    } catch { }

    if (-not $Quiet) { Write-Host '  [5/7] Живая нагрузка: диск, CPU и процессы (2 сек)...' -ForegroundColor DarkGray }

    $diskPerfSamples = @()
    $topIo = @()
    $topCpu = @()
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

        $procPerf = @(Get-CimInstance Win32_PerfFormattedData_PerfProc_Process -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -notin @('_Total', 'Idle') })

        $topIo = @($procPerf | Sort-Object IODataBytesPersec -Descending | Select-Object -First 5 | ForEach-Object {
            [pscustomobject]@{
                Name     = [string]$_.Name
                PID      = [int]$_.IDProcess
                ReadMBs  = [math]::Round($_.IOReadBytesPersec / 1MB, 2)
                WriteMBs = [math]::Round($_.IOWriteBytesPersec / 1MB, 2)
                TotalMBs = [math]::Round($_.IODataBytesPersec / 1MB, 2)
                CpuPct   = [int]$_.PercentProcessorTime
            }
        })

        $topCpu = @($procPerf | Sort-Object PercentProcessorTime -Descending | Select-Object -First 5 | ForEach-Object {
            [pscustomobject]@{
                Name   = [string]$_.Name
                PID    = [int]$_.IDProcess
                CpuPct = [math]::Round([double]$_.PercentProcessorTime / [math]::Max(1, $cpuInfo.Threads), 1)
            }
        })
    } catch { }

    if (-not $Quiet) { Write-Host '  [6/7] Сеть, службы, питание, автозагрузка и Defender...' -ForegroundColor DarkGray }

    $netAdapters = @()
    try {
        $netAdapters = @(Get-NetAdapter -ErrorAction Stop |
            Where-Object { $_.Status -eq 'Up' -and $_.HardwareInterface } |
            ForEach-Object {
                [pscustomobject]@{
                    Name      = [string]$_.Name
                    Desc      = [string]$_.InterfaceDescription
                    LinkSpeed = [string]$_.LinkSpeed
                    MediaType = [string]$_.PhysicalMediaType
                }
            })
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

    $defenderCpu = $null
    $defenderRealtime = $null
    try {
        $mp = Get-MpComputerStatus -ErrorAction Stop
        $defenderRealtime = [bool]$mp.RealTimeProtectionEnabled
        $defenderCpu = [int](Get-MpPreference -ErrorAction Stop).ScanAvgCPULoadFactor
    } catch { }

    $pendingNgen = $false
    try {
        if (Get-Process -Name 'mscorsvw' -ErrorAction SilentlyContinue) { $pendingNgen = $true }
    } catch { }

    if (-not $Quiet) { Write-Host '  [7/7] Журнал ошибок, время загрузки и мусор...' -ForegroundColor DarkGray }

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

    $bootStats = @()
    $bootBottlenecks = @()
    try {
        $bEv = @(Get-WinEvent -FilterHashtable @{ LogName = 'Microsoft-Windows-Diagnostics-Performance/Operational'; Id = 100 } -MaxEvents 3 -ErrorAction Stop)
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

    $tempUserBytes = Get-FolderSizeBytes -Path $env:TEMP
    $tempWinBytes  = Get-FolderSizeBytes -Path 'C:\Windows\Temp'
    $wuDlBytes     = Get-FolderSizeBytes -Path 'C:\Windows\SoftwareDistribution\Download'
    $winOldBytes   = Get-FolderSizeBytes -Path 'C:\Windows.old'
    $totalJunkMB   = [math]::Round(($tempUserBytes + $tempWinBytes + $wuDlBytes) / 1MB, 1)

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

    # --- SMART FINDINGS & ACTIONABLE ADVICE ---
    $findings = New-Object System.Collections.Generic.List[object]
    function Add-Finding([string]$Severity, [string]$Area, [string]$Message, [string[]]$FixIds) {
        $findings.Add([pscustomobject]@{
            Severity = $Severity
            Area     = $Area
            Message  = $Message
            FixIds   = @($FixIds)
        })
    }

    # Pending reboot & long uptime
    if ($pendingRebootReasons.Count -gt 0) {
        Add-Finding 'WARN' 'Система' "Ожидается перезагрузка Windows ($($pendingRebootReasons -join ', ')) — обновления и драйверы не завершены." @()
    } elseif ($uptime.TotalHours -ge 72) {
        Add-Finding 'INFO' 'Система' "ПК не перезагружался $([math]::Round($uptime.TotalHours / 24, 1)) дн. — простая перезагрузка часто снимает накопленные утечки ОЗУ и лаги." @()
    }

    # CPU findings
    if ($cpuInfo.LoadPct -ge 85) {
        $cpuTop = ($topCpu | Select-Object -First 1)
        $extra = if ($cpuTop) { " Лидер: $($cpuTop.Name) ($($cpuTop.CpuPct)%)." } else { '' }
        Add-Finding 'WARN' 'CPU' "Высокая загрузка процессора прямо сейчас: $($cpuInfo.LoadPct)%.$extra" @('P1', 'P4')
    }
    if ($cpuInfo.BaseMHz -gt 0 -and $cpuInfo.CurrentMHz -gt 0 -and $cpuInfo.CurrentMHz -lt ($cpuInfo.BaseMHz * 0.55) -and $cpuInfo.LoadPct -ge 30) {
        Add-Finding 'WARN' 'CPU' "Частота CPU просела ($($cpuInfo.CurrentMHz) из $($cpuInfo.BaseMHz) МГц при нагрузке $($cpuInfo.LoadPct)%) — возможен перегрев или лимит питания." @('P1')
    }

    # GPU findings
    foreach ($g in $gpus) {
        if ($g.IsBasicAdapter) {
            Add-Finding 'CRIT' 'GPU' "Используется базовый драйвер Windows ($($g.Name)) — установите официальный драйвер NVIDIA/AMD/Intel!" @()
        } elseif ($null -ne $g.DriverAgeDays -and $g.DriverAgeDays -ge 540) {
            Add-Finding 'INFO' 'GPU' "$($g.Name): драйверу $([math]::Round($g.DriverAgeDays / 30)) мес. ($($g.DriverDate)) — проверьте свежее обновление." @()
        }
        if ($g.VramGB -ge 4 -and $null -ne $g.RefreshHz -and $g.RefreshHz -eq 60 -and -not $boardInfo.IsLaptop) {
            Add-Finding 'INFO' 'GPU' "$($g.Name): активна частота 60 Гц ($($g.Resolution)). Если монитор поддерживает 120/144+ Гц, переключите в Параметрах экрана." @()
        }
    }
    if ($hagsRaw -ne 2 -and @($gpus | Where-Object { $_.VramGB -ge 4 -and -not $_.IsBasicAdapter }).Count -gt 0) {
        Add-Finding 'INFO' 'GPU' "Аппаратное планирование GPU (HAGS) сейчас '$hagsStatus' — можно протестировать включение в играх." @('G1')
    }

    # RAM hardware & usage findings
    if ($ramTotalSlots -ge 2 -and $ramSticks.Count -eq 1) {
        Add-Finding 'WARN' 'ОЗУ' "Установлена 1 планка ОЗУ (одноканальный режим, 1/$ramTotalSlots слотов) — вторая такая же планка заметно поднимет FPS и отзывчивость." @()
    }
    $slowStick = @($ramSticks | Where-Object {
        ($_.ActualMHz -gt 0 -and $_.RatedMHz -gt 0 -and $_.ActualMHz -lt $_.RatedMHz) -or
        ($_.Type -eq 'DDR4' -and $_.ActualMHz -gt 0 -and $_.ActualMHz -le 2400) -or
        ($_.Type -eq 'DDR5' -and $_.ActualMHz -gt 0 -and $_.ActualMHz -le 4800)
    } | Select-Object -First 1)
    if ($slowStick.Count -gt 0) {
        $st = $slowStick[0]
        Add-Finding 'INFO' 'ОЗУ' "Память $($st.Type) работает на $($st.ActualMHz) МГц — проверьте, включён ли профиль XMP/DOCP/EXPO в BIOS (может дать бесплатный прирост скорости)." @()
    }
    if ($usedRamPct -ge 80) {
        $topR = ($topRam | Select-Object -First 3 | ForEach-Object { "$($_.Name) ($($_.RAM_MB) МБ)" }) -join ', '
        Add-Finding 'WARN' 'ОЗУ' "Занято $usedRamPct% ОЗУ (свободно $freeRamGB из $totalRamGB ГБ). Крупнейшие: $topR." @('R3', 'R4', 'R5')
    }
    foreach ($pf in $pfUsage) {
        if ($pf.TempPageFile) {
            Add-Finding 'WARN' 'ОЗУ' 'Используется временный файл подкачки — проверьте конфигурацию виртуальной памяти.' @('R2')
        } elseif ($pf.AllocatedMB -gt 0 -and $pf.PeakUsageMB / $pf.AllocatedMB -ge 0.85) {
            Add-Finding 'WARN' 'ОЗУ' "Пик файла подкачки ($($pf.PeakUsageMB) МБ) близок к выделенному размеру ($($pf.AllocatedMB) МБ)." @('R2')
        }
    }

    # Disk health / latency / temp findings
    foreach ($d in $disks) {
        if ($d.HealthStatus -ne 'Healthy') {
            Add-Finding 'CRIT' 'Диск' "$($d.FriendlyName): статус здоровья '$($d.HealthStatus)' — срочно сделайте бэкап личных данных!" @()
        }
        if ($d.MediaType -eq 'SSD') {
            if ($null -ne $d.Temperature -and $d.Temperature -ge 50) {
                $sev = if ($d.Temperature -ge 65) { 'CRIT' } else { 'WARN' }
                Add-Finding $sev 'Диск' "$($d.FriendlyName) (SSD): высокая температура $($d.Temperature) C — проверьте обдув и пыль (возможен троттлинг)." @()
            }
            if (($null -ne $d.ReadLatencyMaxMs -and $d.ReadLatencyMaxMs -ge 2000) -or ($null -ne $d.WriteLatencyMaxMs -and $d.WriteLatencyMaxMs -ge 2000)) {
                Add-Finding 'WARN' 'Диск' "$($d.FriendlyName) (SSD): большие пиковые задержки (Read=$($d.ReadLatencyMaxMs) мс, Write=$($d.WriteLatencyMaxMs) мс, Flush=$($d.FlushLatencyMaxMs) мс). Характерно для переполненного/горячего или бюджетного DRAM-less SSD." @('D1', 'D2', 'D3')
            }
        }
    }

    if ($sysDiskMedia -eq 'HDD') {
        Add-Finding 'CRIT' 'Диск' 'Windows установлена на обычный HDD — перенос системы на SSD ускорит загрузку и отклик в 5–10 раз.' @()
    }

    foreach ($v in $volumes) {
        if ($v.FreePct -lt 15) {
            $sev = if ($v.FreePct -lt 8) { 'CRIT' } else { 'WARN' }
            Add-Finding $sev 'Место' "Диск $($v.DriveLetter): свободно всего $($v.FreeGB) ГБ ($($v.FreePct)%). Для быстрой работы SSD желательно держать от 15–20% свободными." @('D8', 'D6')
        }
    }

    if ($diskErrorsCount -gt 0) {
        $topErr = ($diskErrorSummary | Select-Object -First 2 | ForEach-Object { "$($_.Source) x$($_.Count)" }) -join ', '
        Add-Finding 'CRIT' 'Диск' "За 14 дней найдено $diskErrorsCount ошибок/предупреждений диска/контроллера ($topErr). Проверьте SATA-кабель, порт, питание и SMART." @()
    }

    if ($hasSsd -and $trimDisabled -ne 0) {
        Add-Finding 'WARN' 'SSD' "TRIM отключён (DisableDeleteNotify=$trimDisabled) — производительность SSD будет падать." @('D1')
    }
    if ($hasSsd -and $disableLastAccess -ne 1) {
        Add-Finding 'INFO' 'SSD' "Включено обновление времени последнего доступа (DisableLastAccess=$disableLastAccess) — лишние записи метаданных." @('D2')
    }

    foreach ($dp in $diskPerfSamples) {
        if ($dp.DiskTimePct -ge 85) {
            $ioCulprit = ($topIo | Where-Object { $_.TotalMBs -gt 1 } | Select-Object -First 1)
            $extra = if ($ioCulprit) { " Лидер I/O: $($ioCulprit.Name) ($($ioCulprit.TotalMBs) МБ/с)." } else { '' }
            Add-Finding 'WARN' 'Нагрузка' "Диск $($dp.Name) прямо сейчас загружен на $($dp.DiskTimePct)% (очередь=$($dp.QueueLen), R=$($dp.ReadMBs) / W=$($dp.WriteMBs) МБ/с).$extra" @()
        }
    }

    # Network
    foreach ($na in $netAdapters) {
        if ($na.LinkSpeed -eq '100 Mbps' -and $na.MediaType -match '802\.3|Ethernet') {
            Add-Finding 'INFO' 'Сеть' "$($na.Name): соединение Ethernet работает на 100 Мбит/с — если тариф/роутер гигабитный, проверьте кабель или порт." @()
        }
    }

    # Services & Power
    $sysMain = $services | Where-Object { $_.Name -eq 'SysMain' }
    if ($sysDiskMedia -eq 'SSD' -and $sysMain -and $sysMain.StartType -ne 'Disabled') {
        Add-Finding 'INFO' 'Службы' 'SysMain (Superfetch) работает на системном SSD — может вызывать лишние скачки I/O на бюджетных SSD.' @('D3')
    }
    $diagTrack = $services | Where-Object { $_.Name -eq 'DiagTrack' }
    if ($diagTrack -and $diagTrack.StartType -ne 'Disabled') {
        Add-Finding 'INFO' 'Службы' 'Служба телеметрии DiagTrack активна (лишняя фоновая активность диска и сети).' @('P3')
    }
    if ($fastStartup -eq 1) {
        Add-Finding 'INFO' 'Загрузка' 'Включён «Быстрый запуск» (HiberbootEnabled=1) — иногда затягивает старт и оставляет зависшие состояния драйверов.' @('D5')
    }
    if ($hibernateEnabled -and $hiberSizeGB -gt 1) {
        Add-Finding 'INFO' 'Место' "Файл гибернации hiberfil.sys занимает $hiberSizeGB ГБ на $env:SystemDrive. Если гибернация не нужна, её можно отключить." @('D6')
    }
    if ($hasHdd -and $null -ne $diskIdleAc -and $diskIdleAc -gt 0) {
        Add-Finding 'INFO' 'HDD' "Включено засыпание HDD через $diskIdleAc сек — возможны паузы при обращении к диску." @('D4')
    }
    if ($null -ne $aspmAc -and $aspmAc -gt 0) {
        Add-Finding 'INFO' 'Питание' "PCIe ASPM включён ($aspmAc) — отключение помогает от микрофризов контроллеров/NVMe." @('P2')
    }
    if ($powerSchemeGuid -and $powerSchemeGuid -ne '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c') {
        if ($boardInfo.IsLaptop) {
            Add-Finding 'INFO' 'Питание' 'Активна энергосберегающая/сбалансированная схема питания (для ноутбука от батареи это нормально; для игр от сети можно выбрать P1).' @()
        } else {
            Add-Finding 'INFO' 'Питание' 'Активна не «Высокая производительность».' @('P1')
        }
    }

    # Startup / Edge / GameDVR / Defender
    if ($edgeRun.Count -gt 0 -or $edgeBoost -ne 0 -or $edgeBg -ne 0) {
        Add-Finding 'INFO' 'Автозагрузка' 'Edge Startup Boost / фоновый режим / автозапуск активны (часто тормозят вход в Windows).' @('R4')
    }
    if ($startupEntries.Count -ge 5) {
        Add-Finding 'INFO' 'Автозагрузка' "В автозагрузке $($startupEntries.Count) элементов — лишние программы замедляют вход в систему." @('R5')
    }
    if ($null -eq $gameDvr -or $gameDvr -ne 0) {
        Add-Finding 'INFO' 'Система' 'Фоновая запись Game DVR включена (лишняя нагрузка в играх и в фоне).' @('P6')
    }
    if ($null -ne $defenderCpu -and $defenderCpu -gt 25) {
        Add-Finding 'INFO' 'Defender' "Лимит нагрузки фоновой проверки Defender: $defenderCpu%. Можно безопасно снизить до 20%." @('P4')
    }
    if ($null -ne $defenderRealtime -and -not $defenderRealtime) {
        Add-Finding 'WARN' 'Защита' 'Защита Microsoft Defender в реальном времени выключена (проверьте, установлен ли другой антивирус).' @()
    }

    # Junk & Windows.old
    if ($winOldBytes -gt 1GB) {
        Add-Finding 'INFO' 'Мусор' "Папка C:\Windows.old занимает $([math]::Round($winOldBytes / 1GB, 1)) ГБ — если откат версии Windows не нужен, её можно удалить через «Очистку диска»." @()
    }
    if ($totalJunkMB -ge 500) {
        Add-Finding 'WARN' 'Мусор' "Накопилось $([math]::Round($totalJunkMB / 1024, 2)) ГБ временных файлов и кэша обновлений." @('D8')
    } elseif ($totalJunkMB -ge 100) {
        Add-Finding 'INFO' 'Мусор' "Временные файлы и кэш обновлений: $totalJunkMB МБ." @('D8')
    }

    # Boot time & .NET & DISM
    if ($bootStats.Count -gt 0) {
        $latest = $bootStats[0]
        if ($latest.BootSec -ge 60) {
            $culprit = ($bootBottlenecks | Sort-Object TotalMs -Descending | Select-Object -First 1)
            $extra = if ($culprit) { " Заметный процесс: $($culprit.Name) ($([math]::Round($culprit.TotalMs/1000,1)) сек)." } else { '' }
            Add-Finding 'WARN' 'Загрузка' "Последняя загрузка Windows заняла $($latest.BootSec) сек (до рабочего стола $($latest.MainSec) сек, после $($latest.PostSec) сек).$extra" @('D5', 'R4', 'R5', 'P7')
        }
    }
    if ($pendingNgen) {
        Add-Finding 'INFO' 'Загрузка' 'Обнаружен процесс mscorsvw.exe (оптимизация .NET) — можно дожать очередь сразу, чтобы он не тормозил следующие запуски.' @('P7')
    }
    if ($dismRepairable) {
        Add-Finding 'CRIT' 'Система' 'Хранилище компонентов Windows (WinSxS) повреждено — требуется DISM /RestoreHealth + sfc /scannow.' @('S2')
    }

    if ($findings.Count -eq 0) {
        Add-Finding 'OK' 'Система' 'Явных проблем не найдено — система в отличном состоянии.' @()
    }

    # Compute rough health score (0..100)
    $score = 100
    foreach ($f in $findings) {
        switch ($f.Severity) {
            'CRIT' { $score -= 20 }
            'WARN' { $score -= 8 }
            'INFO' { $score -= 2 }
        }
    }
    $score = [math]::Max(5, [math]::Min(100, $score))

    # Only include safe one-shot tweak IDs in RecommendedIds (skip interactive/disruptive ones like D6/R5/S2/G1 unless noted!)
    $autoSafePool = @('D1', 'D2', 'D3', 'D4', 'D5', 'D7', 'D8', 'R4', 'P1', 'P2', 'P3', 'P4', 'P5', 'P6', 'P7')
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
        CPU                  = $cpuInfo
        GPUs                 = $gpus
        HagsStatus           = $hagsStatus
        TotalRamGB           = $totalRamGB
        FreeRamGB            = $freeRamGB
        UsedRamPct           = $usedRamPct
        RamTotalSlots        = $ramTotalSlots
        RamSticks            = $ramSticks
        MemoryCompression    = $memCompression
        AutoPagefile         = $autoPagefile
        Pagefiles            = $pfUsage
        TopRam               = $topRam
        TopCpu               = $topCpu
        SysDiskMedia         = $sysDiskMedia
        HasSsd               = $hasSsd
        HasHdd               = $hasHdd
        Disks                = $disks
        Volumes              = $volumes
        TrimDisabled         = $trimDisabled
        DisableLastAccess    = $disableLastAccess
        DiskPerfSamples      = $diskPerfSamples
        TopIo                = $topIo
        NetAdapters          = $netAdapters
        Services             = $services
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
        DiskErrorsCount      = $diskErrorsCount
        DiskErrorSummary     = $diskErrorSummary
        BootStats            = $bootStats
        BootBottlenecks      = $bootBottlenecks
        TempUserMB           = [math]::Round($tempUserBytes / 1MB, 1)
        TempWinMB            = [math]::Round($tempWinBytes / 1MB, 1)
        WuDownloadMB         = [math]::Round($wuDlBytes / 1MB, 1)
        WinOldGB             = [math]::Round($winOldBytes / 1GB, 2)
        TotalJunkMB          = $totalJunkMB
        DismStatus           = $dismStatus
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
    [void]$sb.AppendLine("=== WinPulse v1.1 Diagnostic Report ($($Diag.Timestamp)) ===")
    [void]$sb.AppendLine("Score: $($Diag.HealthScore)/100 | Admin: $($Diag.IsAdmin) | OS: $($Diag.OS)")
    [void]$sb.AppendLine("Board: $($Diag.Board.Manufacturer) $($Diag.Board.Product) | BIOS: $($Diag.Board.BiosVersion) ($($Diag.Board.BiosDate)) | Laptop: $($Diag.Board.IsLaptop)")
    [void]$sb.AppendLine("CPU: $($Diag.CPU.Name) | $($Diag.CPU.Cores)C/$($Diag.CPU.Threads)T | $($Diag.CPU.CurrentMHz)/$($Diag.CPU.BaseMHz) MHz | Load: $($Diag.CPU.LoadPct)% | L3: $($Diag.CPU.L3CacheMB) MB | Virt: $($Diag.CPU.Virtualization)")
    [void]$sb.AppendLine("RAM: $($Diag.FreeRamGB) GB free / $($Diag.TotalRamGB) GB total ($($Diag.UsedRamPct)% used) | Slots: $($Diag.RamSticks.Count)/$($Diag.RamTotalSlots) | Compression: $($Diag.MemoryCompression)")
    [void]$sb.AppendLine("Uptime: $($Diag.UptimeHours) h | PendingReboot: $($Diag.PendingRebootReasons -join ',') | System disk: $($Diag.SysDiskMedia)")
    [void]$sb.AppendLine("HAGS: $($Diag.HagsStatus) | FastStartup: $($Diag.FastStartup) | Hibernate: $($Diag.HibernateEnabled) ($($Diag.HiberSizeGB) GB)")
    [void]$sb.AppendLine("TRIM DisableDeleteNotify: $($Diag.TrimDisabled) | DisableLastAccess: $($Diag.DisableLastAccess)")
    [void]$sb.AppendLine("Power: $($Diag.PowerSchemeLine) | DiskIdleAC: $($Diag.DiskIdleAc)s | ASPM: $($Diag.AspmAc)")
    [void]$sb.AppendLine("Defender: Realtime=$($Diag.DefenderRealtime) | ScanAvgCPULoadFactor=$($Diag.DefenderCpu)")
    [void]$sb.AppendLine("Junk: Total=$($Diag.TotalJunkMB) MB (UserTemp=$($Diag.TempUserMB), WinTemp=$($Diag.TempWinMB), WU=$($Diag.WuDownloadMB)) | Windows.old=$($Diag.WinOldGB) GB")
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
    [void]$sb.AppendLine("--- TOP CPU PROCESSES ---")
    [void]$sb.AppendLine((($Diag.TopCpu | Format-Table -AutoSize | Out-String -Width 180).Trim()))
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("--- TOP IO PROCESSES ---")
    [void]$sb.AppendLine((($Diag.TopIo | Format-Table -AutoSize | Out-String -Width 180).Trim()))
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("--- TOP RAM PROCESSES ---")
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
