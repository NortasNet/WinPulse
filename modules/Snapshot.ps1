# WinPulse - Snapshot & Rollback Module
# Captures exact before-state of every parameter WinPulse can modify
# and restores all or selected parameters cleanly.

Set-StrictMode -Version Latest

$script:ManagedServices = @('SysMain', 'DiagTrack', 'WerSvc', 'WSearch')

$script:ManagedRegistryValues = @(
    @{ Id = 'FastStartup';     Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power'; Name = 'HiberbootEnabled' }
    @{ Id = 'EdgeBoost';       Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge';                       Name = 'StartupBoostEnabled' }
    @{ Id = 'EdgeBackground';  Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge';                       Name = 'BackgroundModeEnabled' }
    @{ Id = 'GameDVR_Policy';  Path = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR';            Name = 'AllowGameDVR' }
    @{ Id = 'GameDVR_User';    Path = 'HKCU:\System\GameConfigStore';                                 Name = 'GameDVR_Enabled' }
    @{ Id = 'GameDVR_Capture'; Path = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\GameDVR';      Name = 'AppCaptureEnabled' }
    @{ Id = 'MenuShowDelay';      Path = 'HKCU:\Control Panel\Desktop';                                               Name = 'MenuShowDelay' }
    @{ Id = 'Transparency';       Path = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Themes\Personalize';      Name = 'EnableTransparency' }
    @{ Id = 'HwSchMode';          Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers';                    Name = 'HwSchMode' }
    @{ Id = 'Win32Priority';      Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl';                    Name = 'Win32PrioritySeparation' }
    @{ Id = 'PowerThrottlingOff'; Path = 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling';              Name = 'PowerThrottlingOff' }
    @{ Id = 'BgAccessDisabled';   Path = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications'; Name = 'GlobalUserDisabled' }
    @{ Id = 'GameBarNexus';       Path = 'HKCU:\SOFTWARE\Microsoft\GameBar';                                          Name = 'UseNexusForGameBarEnabled' }
    @{ Id = 'GameBarStartup';     Path = 'HKCU:\SOFTWARE\Microsoft\GameBar';                                          Name = 'ShowStartupPanel' }
    @{ Id = 'NetThrottling';      Path = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'; Name = 'NetworkThrottlingIndex' }
)

$script:StartupRunPaths = @(
    'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'
    'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'
)

function Get-WinPulseBackupDir {
    param([string]$RootDir)
    $dir = Join-Path $RootDir 'backups'
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
    }
    return $dir
}

function Get-RegistryValueSnapshot {
    param(
        [string]$Path,
        [string]$Name
    )
    if (-not (Test-Path -LiteralPath $Path)) {
        return [ordered]@{
            Path      = $Path
            Name      = $Name
            KeyExists = $false
            Exists    = $false
            Kind      = $null
            Value     = $null
        }
    }
    $key = Get-Item -LiteralPath $Path -ErrorAction SilentlyContinue
    if ($null -eq $key) {
        return [ordered]@{ Path = $Path; Name = $Name; KeyExists = $false; Exists = $false; Kind = $null; Value = $null }
    }
    $propNames = $key.GetValueNames()
    if ($propNames -contains $Name) {
        $kind = $key.GetValueKind($Name).ToString()
        $val = $key.GetValue($Name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        return [ordered]@{
            Path      = $Path
            Name      = $Name
            KeyExists = $true
            Exists    = $true
            Kind      = $kind
            Value     = $val
        }
    }
    return [ordered]@{
        Path      = $Path
        Name      = $Name
        KeyExists = $true
        Exists    = $false
        Kind      = $null
        Value     = $null
    }
}

function Restore-RegistryValueSnapshot {
    param($Entry)
    $path = [string]$Entry.Path
    $name = [string]$Entry.Name
    if (-not [bool]$Entry.Exists) {
        if (Test-Path -LiteralPath $path) {
            $item = Get-Item -LiteralPath $path -ErrorAction SilentlyContinue
            if ($item -and ($item.GetValueNames() -contains $name)) {
                Remove-ItemProperty -LiteralPath $path -Name $name -ErrorAction Stop
            }
        }
        return "Удалён параметр $name (ранее отсутствовал)"
    }
    if (-not (Test-Path -LiteralPath $path)) {
        New-Item -Path $path -Force | Out-Null
    }
    $kind = if ($Entry.Kind) { [string]$Entry.Kind } else { 'String' }
    $val = $Entry.Value
    switch ($kind) {
        'DWord'  { Set-ItemProperty -LiteralPath $path -Name $name -Type DWord -Value ([int]$val) -ErrorAction Stop }
        'QWord'  { Set-ItemProperty -LiteralPath $path -Name $name -Type QWord -Value ([long]$val) -ErrorAction Stop }
        'ExpandString' { Set-ItemProperty -LiteralPath $path -Name $name -Type ExpandString -Value ([string]$val) -ErrorAction Stop }
        default  { Set-ItemProperty -LiteralPath $path -Name $name -Type String -Value ([string]$val) -ErrorAction Stop }
    }
    return "Восстановлен $name = $val ($kind)"
}

function Get-PowerCfgIndex {
    param(
        [string]$SubGroup,
        [string]$Setting
    )
    try {
        $lines = @(powercfg /query SCHEME_CURRENT $SubGroup $Setting 2>&1 | ForEach-Object { [string]$_ })
        $hexLines = @($lines | Where-Object { $_ -match ':\s*0x[0-9a-fA-F]+' })
        if ($hexLines.Count -ge 2) {
            # On localized Windows, AC and DC current indices are the last two hex entries
            $acLine = $hexLines[$hexLines.Count - 2]
            if ($acLine -match '(0x[0-9a-fA-F]+)') {
                return [Convert]::ToInt64($matches[1], 16)
            }
        } elseif ($hexLines.Count -eq 1) {
            if ($hexLines[0] -match '(0x[0-9a-fA-F]+)') {
                return [Convert]::ToInt64($matches[1], 16)
            }
        }
    } catch { }
    return $null
}

function Get-PowerSchemeGuid {
    try {
        $out = (powercfg /getactivescheme 2>&1 | Out-String)
        if ($out -match '([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})') {
            return $matches[1].ToLowerInvariant()
        }
    } catch { }
    return $null
}

function Get-HibernateEnabled {
    try {
        $hibPath = Join-Path $env:SystemDrive 'hiberfil.sys'
        if (Test-Path -LiteralPath $hibPath -ErrorAction SilentlyContinue) {
            return $true
        }
        $key = Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' -Name HibernateEnabled -ErrorAction SilentlyContinue
        if ($null -ne $key -and $null -ne $key.HibernateEnabled) {
            return ([int]$key.HibernateEnabled -eq 1)
        }
    } catch { }
    return $false
}

function Get-DnsSnapshot {
    $list = @()
    try {
        foreach ($na in @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' -and $_.HardwareInterface })) {
            $cfg = Get-DnsClientServerAddress -InterfaceIndex $na.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue
            $addrs = if ($cfg -and $cfg.ServerAddresses) { @($cfg.ServerAddresses) } else { @() }
            $regPath = "HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces\$($na.InterfaceGuid)"
            $staticNs = ''
            if (Test-Path -LiteralPath $regPath) {
                $k = Get-Item -LiteralPath $regPath -ErrorAction SilentlyContinue
                if ($k -and ($k.GetValueNames() -contains 'NameServer')) {
                    $staticNs = [string]$k.GetValue('NameServer')
                }
            }
            $list += [ordered]@{
                InterfaceAlias = [string]$na.Name
                InterfaceIndex = [int]$na.ifIndex
                IsStatic       = (-not [string]::IsNullOrWhiteSpace($staticNs))
                ServerAddresses = $addrs
            }
        }
    } catch { }
    return @($list)
}

function Get-FsutilNumericValue {
    param([string]$QueryName)
    try {
        $out = (fsutil behavior query $QueryName 2>&1 | Out-String)
        $line = ($out -split "`r?`n" | Where-Object { $_ -match '[=:]\s*\d+' } | Select-Object -First 1)
        if ($line -and $line -match '[=:]\s*(\d+)') {
            return [int]$matches[1]
        }
    } catch { }
    return $null
}

function Get-StartupRunEntries {
    $items = New-Object System.Collections.Generic.List[object]
    foreach ($rp in $script:StartupRunPaths) {
        if (-not (Test-Path -LiteralPath $rp)) { continue }
        $key = Get-Item -LiteralPath $rp -ErrorAction SilentlyContinue
        if (-not $key) { continue }
        foreach ($name in $key.GetValueNames()) {
            if ([string]::IsNullOrWhiteSpace($name)) { continue }
            $val = [string]$key.GetValue($name, '')
            $kind = $key.GetValueKind($name).ToString()
            $items.Add([ordered]@{
                Path  = $rp
                Name  = $name
                Value = $val
                Kind  = $kind
            })
        }
    }
    return @($items.ToArray())
}

function New-WinPulseSnapshot {
    param(
        [string]$RootDir,
        [string]$Label = 'Manual snapshot'
    )
    $backupDir = Get-WinPulseBackupDir -RootDir $RootDir
    $now = Get-Date

    # Services
    $services = @()
    foreach ($sName in $script:ManagedServices) {
        $svc = Get-Service -Name $sName -ErrorAction SilentlyContinue
        if ($svc) {
            $wmi = Get-CimInstance Win32_Service -Filter "Name='$sName'" -ErrorAction SilentlyContinue
            $startMode = if ($wmi) { [string]$wmi.StartMode } else { [string]$svc.StartType }
            $services += [ordered]@{
                Name      = $svc.Name
                Status    = [string]$svc.Status
                StartType = [string]$svc.StartType
                StartMode = $startMode
            }
        }
    }

    # Registry
    $reg = @()
    foreach ($entry in $script:ManagedRegistryValues) {
        $snap = Get-RegistryValueSnapshot -Path $entry.Path -Name $entry.Name
        $snap['Id'] = $entry.Id
        $reg += $snap
    }

    # Startup Run entries
    $startup = @(Get-StartupRunEntries)

    # Power
    $power = [ordered]@{
        SchemeGuid       = Get-PowerSchemeGuid
        DiskIdleAcSec    = Get-PowerCfgIndex -SubGroup 'SUB_DISK' -Setting 'DISKIDLE'
        AspmAc           = Get-PowerCfgIndex -SubGroup 'SUB_PCIEXPRESS' -Setting 'ASPM'
        HibernateEnabled = Get-HibernateEnabled
    }

    # Fsutil
    $fsutil = [ordered]@{
        DisableLastAccess   = Get-FsutilNumericValue -QueryName 'DisableLastAccess'
        DisableDeleteNotify = Get-FsutilNumericValue -QueryName 'DisableDeleteNotify'
        Disable8dot3        = Get-FsutilNumericValue -QueryName 'disable8dot3'
    }

    # Network DNS
    $networkDns = @(Get-DnsSnapshot)

    # Defender
    $defenderScanCpu = $null
    try {
        $mpPref = Get-MpPreference -ErrorAction Stop
        $defenderScanCpu = [int]$mpPref.ScanAvgCPULoadFactor
    } catch { }

    # Memory Compression
    $memComp = $null
    try {
        $mm = Get-MMAgent -ErrorAction Stop
        $memComp = [bool]$mm.MemoryCompression
    } catch { }

    # Pagefile
    $autoPf = $null
    $pfSettings = @()
    try {
        $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction Stop
        $autoPf = [bool]$cs.AutomaticManagedPagefile
        $pfs = @(Get-CimInstance Win32_PageFileSetting -ErrorAction SilentlyContinue)
        foreach ($pf in $pfs) {
            $pfSettings += [ordered]@{
                Name        = [string]$pf.Name
                InitialSize = [int]$pf.InitialSize
                MaximumSize = [int]$pf.MaximumSize
            }
        }
    } catch { }

    $snapshot = [ordered]@{
        SchemaVersion = 1
        CreatedAt     = $now.ToString('yyyy-MM-dd HH:mm:ss')
        ComputerName  = $env:COMPUTERNAME
        UserName      = $env:USERNAME
        Label         = $Label
        Services      = $services
        Registry      = $reg
        Startup       = $startup
        Power         = $power
        Fsutil        = $fsutil
        NetworkDns    = $networkDns
        Defender      = [ordered]@{ ScanAvgCPULoadFactor = $defenderScanCpu }
        Memory        = [ordered]@{ MemoryCompression = $memComp }
        Pagefile      = [ordered]@{
            AutomaticManaged = $autoPf
            Settings         = $pfSettings
        }
    }

    $fileName = "snapshot_$($now.ToString('yyyyMMdd_HHmmss')).json"
    $filePath = Join-Path $backupDir $fileName
    $json = $snapshot | ConvertTo-Json -Depth 8
    [System.IO.File]::WriteAllText($filePath, $json, (New-Object System.Text.UTF8Encoding($true)))

    return [pscustomobject]@{
        Path     = $filePath
        FileName = $fileName
        Snapshot = $snapshot
    }
}

function Get-WinPulseSnapshots {
    param([string]$RootDir)
    $backupDir = Get-WinPulseBackupDir -RootDir $RootDir
    $files = @(Get-ChildItem -LiteralPath $backupDir -Filter 'snapshot_*.json' -File -ErrorAction SilentlyContinue | Sort-Object Name -Descending)
    $list = @()
    foreach ($f in $files) {
        try {
            $raw = [System.IO.File]::ReadAllText($f.FullName, [System.Text.Encoding]::UTF8)
            $data = $raw | ConvertFrom-Json -ErrorAction Stop
            $list += [pscustomobject]@{
                Path      = $f.FullName
                FileName  = $f.Name
                CreatedAt = [string]$data.CreatedAt
                Label     = [string]$data.Label
                Data      = $data
            }
        } catch { }
    }
    return @($list)
}

function Compare-WinPulseSnapshot {
    param($SnapshotData)
    $diffs = @()

    # Services
    foreach ($s in @($SnapshotData.Services)) {
        $cur = Get-Service -Name $s.Name -ErrorAction SilentlyContinue
        if (-not $cur) { continue }
        $curStart = [string]$cur.StartType
        if ($curStart -ne [string]$s.StartType) {
            $diffs += [pscustomobject]@{
                Category = 'Служба'
                Key      = [string]$s.Name
                Saved    = [string]$s.StartType
                Current  = $curStart
            }
        }
    }

    # Registry
    foreach ($r in @($SnapshotData.Registry)) {
        $cur = Get-RegistryValueSnapshot -Path ([string]$r.Path) -Name ([string]$r.Name)
        $savedStr = if ([bool]$r.Exists) { "$($r.Value)" } else { '(отсутствует)' }
        $curStr = if ([bool]$cur.Exists) { "$($cur.Value)" } else { '(отсутствует)' }
        if ($savedStr -ne $curStr) {
            $diffs += [pscustomobject]@{
                Category = 'Реестр'
                Key      = "$(if ($r.Id) { $r.Id } else { $r.Name })"
                Saved    = $savedStr
                Current  = $curStr
            }
        }
    }

    # Startup items missing now (removed by user/optimizer)
    $curStartup = @(Get-StartupRunEntries)
    foreach ($st in @($SnapshotData.Startup)) {
        $found = $curStartup | Where-Object { $_.Path -eq $st.Path -and $_.Name -eq $st.Name }
        if (-not $found) {
            $diffs += [pscustomobject]@{
                Category = 'Автозагрузка'
                Key      = [string]$st.Name
                Saved    = 'Включено'
                Current  = 'Отключено'
            }
        }
    }

    # Power
    $curScheme = Get-PowerSchemeGuid
    if ($SnapshotData.Power.SchemeGuid -and $curScheme -and $curScheme -ne [string]$SnapshotData.Power.SchemeGuid) {
        $diffs += [pscustomobject]@{ Category = 'Питание'; Key = 'Схема питания'; Saved = [string]$SnapshotData.Power.SchemeGuid; Current = $curScheme }
    }
    $curIdle = Get-PowerCfgIndex -SubGroup 'SUB_DISK' -Setting 'DISKIDLE'
    if ($null -ne $SnapshotData.Power.DiskIdleAcSec -and $null -ne $curIdle -and [int64]$curIdle -ne [int64]$SnapshotData.Power.DiskIdleAcSec) {
        $diffs += [pscustomobject]@{ Category = 'Питание'; Key = 'Таймаут HDD (сек)'; Saved = "$($SnapshotData.Power.DiskIdleAcSec)"; Current = "$curIdle" }
    }
    $curAspm = Get-PowerCfgIndex -SubGroup 'SUB_PCIEXPRESS' -Setting 'ASPM'
    if ($null -ne $SnapshotData.Power.AspmAc -and $null -ne $curAspm -and [int64]$curAspm -ne [int64]$SnapshotData.Power.AspmAc) {
        $diffs += [pscustomobject]@{ Category = 'Питание'; Key = 'PCIe ASPM'; Saved = "$($SnapshotData.Power.AspmAc)"; Current = "$curAspm" }
    }
    $curHib = Get-HibernateEnabled
    if ($null -ne $SnapshotData.Power.HibernateEnabled -and [bool]$curHib -ne [bool]$SnapshotData.Power.HibernateEnabled) {
        $diffs += [pscustomobject]@{ Category = 'Питание'; Key = 'Гибернация'; Saved = "$($SnapshotData.Power.HibernateEnabled)"; Current = "$curHib" }
    }

    # Fsutil
    $curLastAcc = Get-FsutilNumericValue -QueryName 'DisableLastAccess'
    if ($null -ne $SnapshotData.Fsutil.DisableLastAccess -and $null -ne $curLastAcc -and [int]$curLastAcc -ne [int]$SnapshotData.Fsutil.DisableLastAccess) {
        $diffs += [pscustomobject]@{ Category = 'Диск'; Key = 'DisableLastAccess'; Saved = "$($SnapshotData.Fsutil.DisableLastAccess)"; Current = "$curLastAcc" }
    }
    if ($SnapshotData.Fsutil.PSObject.Properties['Disable8dot3'] -and $null -ne $SnapshotData.Fsutil.Disable8dot3) {
        $cur83 = Get-FsutilNumericValue -QueryName 'disable8dot3'
        if ($null -ne $cur83 -and [int]$cur83 -ne [int]$SnapshotData.Fsutil.Disable8dot3) {
            $diffs += [pscustomobject]@{ Category = 'Диск'; Key = 'Disable8dot3'; Saved = "$($SnapshotData.Fsutil.Disable8dot3)"; Current = "$cur83" }
        }
    }

    # Network DNS
    if ($SnapshotData.PSObject.Properties['NetworkDns'] -and $SnapshotData.NetworkDns) {
        $curDns = @(Get-DnsSnapshot)
        foreach ($sd in @($SnapshotData.NetworkDns)) {
            $cd = $curDns | Where-Object { $_.InterfaceAlias -eq $sd.InterfaceAlias } | Select-Object -First 1
            if ($cd) {
                $sStr = if ([bool]$sd.IsStatic) { (@($sd.ServerAddresses) -join ',') } else { 'DHCP' }
                $cStr = if ([bool]$cd.IsStatic) { (@($cd.ServerAddresses) -join ',') } else { 'DHCP' }
                if ($sStr -ne $cStr) {
                    $diffs += [pscustomobject]@{ Category = 'Сеть'; Key = "DNS ($($sd.InterfaceAlias))"; Saved = $sStr; Current = $cStr }
                }
            }
        }
    }

    # Defender
    if ($null -ne $SnapshotData.Defender.ScanAvgCPULoadFactor) {
        try {
            $curCpu = [int](Get-MpPreference -ErrorAction Stop).ScanAvgCPULoadFactor
            if ($curCpu -ne [int]$SnapshotData.Defender.ScanAvgCPULoadFactor) {
                $diffs += [pscustomobject]@{ Category = 'Defender'; Key = 'ScanAvgCPULoadFactor'; Saved = "$($SnapshotData.Defender.ScanAvgCPULoadFactor)"; Current = "$curCpu" }
            }
        } catch { }
    }

    # Memory Compression
    if ($null -ne $SnapshotData.Memory.MemoryCompression) {
        try {
            $curMc = [bool](Get-MMAgent -ErrorAction Stop).MemoryCompression
            if ($curMc -ne [bool]$SnapshotData.Memory.MemoryCompression) {
                $diffs += [pscustomobject]@{ Category = 'Память'; Key = 'MemoryCompression'; Saved = "$($SnapshotData.Memory.MemoryCompression)"; Current = "$curMc" }
            }
        } catch { }
    }

    # Pagefile
    if ($null -ne $SnapshotData.Pagefile.AutomaticManaged) {
        try {
            $curAuto = [bool](Get-CimInstance Win32_ComputerSystem -ErrorAction Stop).AutomaticManagedPagefile
            if ($curAuto -ne [bool]$SnapshotData.Pagefile.AutomaticManaged) {
                $diffs += [pscustomobject]@{ Category = 'Память'; Key = 'Авто файл подкачки'; Saved = "$($SnapshotData.Pagefile.AutomaticManaged)"; Current = "$curAuto" }
            }
        } catch { }
    }

    return @($diffs)
}

function Restore-WinPulseSnapshot {
    param(
        $SnapshotData,
        [string[]]$Categories = @('ALL')
    )
    $all = ($Categories -contains 'ALL')
    $log = New-Object System.Collections.Generic.List[string]

    if ($all -or ($Categories -contains 'Services')) {
        foreach ($s in @($SnapshotData.Services)) {
            try {
                $targetStart = [string]$s.StartType
                if ($targetStart -notin @('Automatic', 'Manual', 'Disabled')) {
                    switch ([string]$s.StartMode) {
                        'Auto'     { $targetStart = 'Automatic' }
                        'Manual'   { $targetStart = 'Manual' }
                        'Disabled' { $targetStart = 'Disabled' }
                        default    { $targetStart = 'Manual' }
                    }
                }
                Set-Service -Name ([string]$s.Name) -StartupType $targetStart -ErrorAction Stop
                if ([string]$s.Status -eq 'Running') {
                    Start-Service -Name ([string]$s.Name) -ErrorAction SilentlyContinue
                } elseif ([string]$s.Status -eq 'Stopped') {
                    Stop-Service -Name ([string]$s.Name) -Force -ErrorAction SilentlyContinue
                }
                $log.Add("[OK] Служба $($s.Name): StartType=$targetStart, Status=$($s.Status)")
            } catch {
                $log.Add("[ОШИБКА] Служба $($s.Name): $($_.Exception.Message)")
            }
        }
    }

    if ($all -or ($Categories -contains 'Registry')) {
        foreach ($r in @($SnapshotData.Registry)) {
            try {
                $msg = Restore-RegistryValueSnapshot -Entry $r
                $log.Add("[OK] $msg")
            } catch {
                $log.Add("[ОШИБКА] Реестр $($r.Name): $($_.Exception.Message)")
            }
        }
    }

    if ($all -or ($Categories -contains 'Startup')) {
        $curStartup = @(Get-StartupRunEntries)
        foreach ($st in @($SnapshotData.Startup)) {
            $existsNow = $curStartup | Where-Object { $_.Path -eq $st.Path -and $_.Name -eq $st.Name }
            if (-not $existsNow) {
                try {
                    if (-not (Test-Path -LiteralPath ([string]$st.Path))) {
                        New-Item -Path ([string]$st.Path) -Force | Out-Null
                    }
                    $kind = if ($st.Kind) { [string]$st.Kind } else { 'String' }
                    Set-ItemProperty -LiteralPath ([string]$st.Path) -Name ([string]$st.Name) -Type $kind -Value ([string]$st.Value) -ErrorAction Stop
                    $log.Add("[OK] Автозагрузка возвращена: $($st.Name)")
                } catch {
                    $log.Add("[ОШИБКА] Автозагрузка $($st.Name): $($_.Exception.Message)")
                }
            }
        }
    }

    if ($all -or ($Categories -contains 'Power')) {
        if ($SnapshotData.Power.SchemeGuid) {
            try {
                powercfg /setactive ([string]$SnapshotData.Power.SchemeGuid) | Out-Null
                $log.Add("[OK] Схема питания возвращена: $($SnapshotData.Power.SchemeGuid)")
            } catch {
                $log.Add("[ОШИБКА] Схема питания: $($_.Exception.Message)")
            }
        }
        if ($null -ne $SnapshotData.Power.DiskIdleAcSec) {
            try {
                powercfg /setacvalueindex SCHEME_CURRENT SUB_DISK DISKIDLE ([int64]$SnapshotData.Power.DiskIdleAcSec) | Out-Null
                powercfg /setactive SCHEME_CURRENT | Out-Null
                $log.Add("[OK] Таймаут HDD (AC) = $($SnapshotData.Power.DiskIdleAcSec) сек")
            } catch {
                $log.Add("[ОШИБКА] Таймаут HDD: $($_.Exception.Message)")
            }
        }
        if ($null -ne $SnapshotData.Power.AspmAc) {
            try {
                powercfg /setacvalueindex SCHEME_CURRENT SUB_PCIEXPRESS ASPM ([int64]$SnapshotData.Power.AspmAc) | Out-Null
                powercfg /setactive SCHEME_CURRENT | Out-Null
                $log.Add("[OK] PCIe ASPM (AC) = $($SnapshotData.Power.AspmAc)")
            } catch {
                $log.Add("[ОШИБКА] PCIe ASPM: $($_.Exception.Message)")
            }
        }
        if ($null -ne $SnapshotData.Power.HibernateEnabled) {
            try {
                if ([bool]$SnapshotData.Power.HibernateEnabled) {
                    powercfg /h on | Out-Null
                    $log.Add("[OK] Гибернация включена")
                } else {
                    powercfg /h off | Out-Null
                    $log.Add("[OK] Гибернация выключена")
                }
            } catch {
                $log.Add("[ОШИБКА] Гибернация: $($_.Exception.Message)")
            }
        }
    }

    if ($all -or ($Categories -contains 'Fsutil')) {
        if ($null -ne $SnapshotData.Fsutil.DisableLastAccess) {
            try {
                fsutil behavior set DisableLastAccess ([int]$SnapshotData.Fsutil.DisableLastAccess) | Out-Null
                $log.Add("[OK] DisableLastAccess = $($SnapshotData.Fsutil.DisableLastAccess)")
            } catch {
                $log.Add("[ОШИБКА] DisableLastAccess: $($_.Exception.Message)")
            }
        }
        if ($SnapshotData.Fsutil.PSObject.Properties['Disable8dot3'] -and $null -ne $SnapshotData.Fsutil.Disable8dot3) {
            try {
                fsutil behavior set disable8dot3 ([int]$SnapshotData.Fsutil.Disable8dot3) | Out-Null
                $log.Add("[OK] Disable8dot3 = $($SnapshotData.Fsutil.Disable8dot3)")
            } catch {
                $log.Add("[ОШИБКА] Disable8dot3: $($_.Exception.Message)")
            }
        }
    }

    if ($all -or ($Categories -contains 'Network')) {
        if ($SnapshotData.PSObject.Properties['NetworkDns'] -and $SnapshotData.NetworkDns) {
            foreach ($sd in @($SnapshotData.NetworkDns)) {
                try {
                    if ([bool]$sd.IsStatic -and @($sd.ServerAddresses).Count -gt 0) {
                        Set-DnsClientServerAddress -InterfaceIndex ([int]$sd.InterfaceIndex) -ServerAddresses @($sd.ServerAddresses) -ErrorAction Stop
                        $log.Add("[OK] DNS ($($sd.InterfaceAlias)) восстановлен: $(@($sd.ServerAddresses) -join ', ')")
                    } else {
                        Set-DnsClientServerAddress -InterfaceIndex ([int]$sd.InterfaceIndex) -ResetServerAddresses -ErrorAction Stop
                        $log.Add("[OK] DNS ($($sd.InterfaceAlias)) сброшен на DHCP")
                    }
                } catch {
                    $log.Add("[ОШИБКА] DNS ($($sd.InterfaceAlias)): $($_.Exception.Message)")
                }
            }
        }
    }

    if ($all -or ($Categories -contains 'Defender')) {
        if ($null -ne $SnapshotData.Defender.ScanAvgCPULoadFactor) {
            try {
                Set-MpPreference -ScanAvgCPULoadFactor ([int]$SnapshotData.Defender.ScanAvgCPULoadFactor) -ErrorAction Stop
                $log.Add("[OK] Defender ScanAvgCPULoadFactor = $($SnapshotData.Defender.ScanAvgCPULoadFactor)")
            } catch {
                $log.Add("[ОШИБКА] Defender: $($_.Exception.Message)")
            }
        }
    }

    if ($all -or ($Categories -contains 'Memory')) {
        if ($null -ne $SnapshotData.Memory.MemoryCompression) {
            try {
                if ([bool]$SnapshotData.Memory.MemoryCompression) {
                    Enable-MMAgent -MemoryCompression -ErrorAction Stop | Out-Null
                } else {
                    Disable-MMAgent -MemoryCompression -ErrorAction Stop | Out-Null
                }
                $log.Add("[OK] MemoryCompression = $($SnapshotData.Memory.MemoryCompression)")
            } catch {
                $log.Add("[ОШИБКА] MemoryCompression: $($_.Exception.Message)")
            }
        }
        if ($null -ne $SnapshotData.Pagefile.AutomaticManaged) {
            try {
                $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction Stop
                Set-CimInstance -InputObject $cs -Property @{ AutomaticManagedPagefile = [bool]$SnapshotData.Pagefile.AutomaticManaged } -ErrorAction Stop | Out-Null
                if (-not [bool]$SnapshotData.Pagefile.AutomaticManaged) {
                    foreach ($pf in @($SnapshotData.Pagefile.Settings)) {
                        $curPf = Get-CimInstance Win32_PageFileSetting -Filter "Name='$(([string]$pf.Name).Replace('\','\\'))'" -ErrorAction SilentlyContinue
                        if ($curPf) {
                            Set-CimInstance -InputObject $curPf -Property @{
                                InitialSize = [int]$pf.InitialSize
                                MaximumSize = [int]$pf.MaximumSize
                            } -ErrorAction Stop | Out-Null
                        }
                    }
                }
                $log.Add("[OK] Настройки файла подкачки восстановлены (требуется перезагрузка)")
            } catch {
                $log.Add("[ОШИБКА] Файл подкачки: $($_.Exception.Message)")
            }
        }
    }

    return @($log.ToArray())
}

function New-WindowsRestorePointSafe {
    param([string]$Description = "WinPulse $(Get-Date -Format 'yyyy-MM-dd HH:mm')")
    try {
        $sysDrive = "$env:SystemDrive\"
        # Attempt to ensure System Protection is enabled on system drive
        $srKey = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
        $rps = (Get-ItemProperty -LiteralPath $srKey -Name RPSessionInterval -ErrorAction SilentlyContinue)
        if ($null -ne $rps -and [int]$rps.RPSessionInterval -eq 0) {
            return [pscustomobject]@{
                Success = $false
                Message = 'Защита системы (System Restore) отключена в Windows. Включите её для диска C: в «Свойства системы → Защита системы».'
            }
        }

        Checkpoint-Computer -Description $Description -RestorePointType 'MODIFY_SETTINGS' -ErrorAction Stop
        return [pscustomobject]@{
            Success = $true
            Message = "Точка восстановления создана: '$Description'"
        }
    } catch {
        $msg = $_.Exception.Message
        if ($msg -match '1058|disabled|отключ') {
            $msg = 'Защита системы отключена. Включите её для C: (Win+R -> sysdm.cpl -> Защита системы -> Настроить).'
        } elseif ($msg -match '1440|24') {
            $msg = 'Windows ограничивает создание точек восстановления чаще 1 раза в 24 часа — предыдущая уже свежая.'
        }
        return [pscustomobject]@{
            Success = $false
            Message = "Не удалось создать точку восстановления Windows: $msg (локальный JSON-снимок WinPulse при этом работает всегда)."
        }
    }
}
