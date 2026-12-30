# WinPulse - MemGuard (Lightweight Background RAM Optimizer)
# Periodically checks RAM usage and trims inactive background process working sets
# via Win32 EmptyWorkingSet ONLY when RAM exceeds a configured threshold.
# Supports foreground live watch, detached background run, and optional logon task.

param(
    [switch]$MgRunLoop,
    [int]$MgThresholdPct = 80,
    [int]$MgIntervalSec = 60,
    [int]$MgCooldownSec = 120,
    [string]$MgBaseDir = ''
)

Set-StrictMode -Version Latest

$script:MemGuardTaskName = 'WinPulse-MemGuard'

function Get-MemGuardPaths {
    param([string]$BaseDir)
    if ([string]::IsNullOrWhiteSpace($BaseDir)) {
        $BaseDir = if ($PSScriptRoot) { Split-Path -Parent $PSScriptRoot } else { (Get-Location).Path }
    }
    $logDir = Join-Path $BaseDir 'logs'
    if (-not (Test-Path -LiteralPath $logDir)) {
        New-Item -ItemType Directory -Path $logDir -Force | Out-Null
    }
    return [pscustomobject]@{
        RootDir    = $BaseDir
        LogDir     = $logDir
        PidFile    = Join-Path $logDir 'memguard.pid'
        ConfigFile = Join-Path $logDir 'memguard.json'
        LogFile    = Join-Path $logDir 'memguard.log'
        ScriptPath = Join-Path (Join-Path $BaseDir 'modules') 'MemGuard.ps1'
    }
}

function Ensure-WinPulseMemApi {
    $code = @'
using System;
using System.Runtime.InteropServices;
public static class WinPulseMemApi {
    [DllImport("psapi.dll", SetLastError = true)]
    public static extern bool EmptyWorkingSet(IntPtr hProcess);
}
'@
    if (-not ('WinPulseMemApi' -as [type])) {
        Add-Type -TypeDefinition $code -ErrorAction Stop
    }
}

function Invoke-MemGuardTrim {
    param([string[]]$ExcludeNames = @())
    Ensure-WinPulseMemApi
    $baseSkip = @(
        'System', 'Idle', 'Registry', 'Memory Compression', 'Secure System',
        'csrss', 'smss', 'lsass', 'wininit', 'winlogon', 'services', 'dwm',
        'audiodg', 'fontdrvhost', 'svchost', 'MsMpEng', 'powershell', 'pwsh'
    )
    $skipSet = @($baseSkip + $ExcludeNames | ForEach-Object { $_.ToLowerInvariant() })

    $osBefore = Get-CimInstance Win32_OperatingSystem
    $freeBeforeKB = [double]$osBefore.FreePhysicalMemory
    $trimmed = 0

    foreach ($p in (Get-Process -ErrorAction SilentlyContinue)) {
        if ($skipSet -contains $p.ProcessName.ToLowerInvariant()) { continue }
        # Only trim processes holding meaningful RAM (> 40 MB)
        if ($p.WorkingSet64 -lt 40MB) { continue }
        try {
            if ($p.Handle -and [WinPulseMemApi]::EmptyWorkingSet($p.Handle)) {
                $trimmed++
            }
        } catch { }
    }

    Start-Sleep -Milliseconds 600
    $osAfter = Get-CimInstance Win32_OperatingSystem
    $freeAfterKB = [double]$osAfter.FreePhysicalMemory
    $deltaMB = [math]::Round(($freeAfterKB - $freeBeforeKB) / 1024, 1)
    $usedAfterPct = [math]::Round((($osAfter.TotalVisibleMemorySize - $freeAfterKB) / $osAfter.TotalVisibleMemorySize) * 100, 1)

    return [pscustomobject]@{
        TrimmedCount = $trimmed
        FreedMB      = $deltaMB
        FreeAfterGB  = [math]::Round($freeAfterKB / 1MB, 2)
        UsedAfterPct = $usedAfterPct
    }
}

function Get-MemGuardConfig {
    param([string]$RootDir)
    $paths = Get-MemGuardPaths -BaseDir $RootDir
    if (Test-Path -LiteralPath $paths.ConfigFile) {
        try {
            $raw = [System.IO.File]::ReadAllText($paths.ConfigFile, [System.Text.Encoding]::UTF8)
            return ($raw | ConvertFrom-Json -ErrorAction Stop)
        } catch { }
    }
    return [pscustomobject]@{
        ThresholdPct = 80
        IntervalSec  = 60
        CooldownSec  = 120
        ExcludeNames = @()
    }
}

function Save-MemGuardConfig {
    param(
        [string]$RootDir,
        [int]$ThresholdPct = 80,
        [int]$IntervalSec = 60,
        [int]$CooldownSec = 120,
        [string[]]$ExcludeNames = @()
    )
    $paths = Get-MemGuardPaths -BaseDir $RootDir
    $cfg = [ordered]@{
        ThresholdPct = [math]::Max(40, [math]::Min(95, $ThresholdPct))
        IntervalSec  = [math]::Max(15, [math]::Min(600, $IntervalSec))
        CooldownSec  = [math]::Max(30, [math]::Min(900, $CooldownSec))
        ExcludeNames = @($ExcludeNames | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    }
    $json = $cfg | ConvertTo-Json -Depth 4
    [System.IO.File]::WriteAllText($paths.ConfigFile, $json, (New-Object System.Text.UTF8Encoding($true)))
    return $cfg
}

function Get-MemGuardStatus {
    param([string]$RootDir)
    $paths = Get-MemGuardPaths -BaseDir $RootDir
    $running = $false
    $procId = $null
    if (Test-Path -LiteralPath $paths.PidFile) {
        try {
            $txt = ([System.IO.File]::ReadAllText($paths.PidFile)).Trim()
            $parsed = 0
            if ([int]::TryParse($txt, [ref]$parsed)) {
                $p = Get-Process -Id $parsed -ErrorAction SilentlyContinue
                if ($p -and $p.ProcessName -match 'powershell|pwsh') {
                    $running = $true
                    $procId = $parsed
                }
            }
        } catch { }
    }
    $task = Get-ScheduledTask -TaskName $script:MemGuardTaskName -ErrorAction SilentlyContinue
    $cfg = Get-MemGuardConfig -RootDir $RootDir
    return [pscustomobject]@{
        Running      = $running
        PID          = $procId
        Autostart    = ($null -ne $task -and $task.State -ne 'Disabled')
        ThresholdPct = [int]$cfg.ThresholdPct
        IntervalSec  = [int]$cfg.IntervalSec
        CooldownSec  = [int]$cfg.CooldownSec
        ExcludeNames = @($cfg.ExcludeNames)
        LogFile      = $paths.LogFile
    }
}

function Start-MemGuardBackground {
    param(
        [string]$RootDir,
        [int]$ThresholdPct = 80,
        [int]$IntervalSec = 60,
        [int]$CooldownSec = 120
    )
    $st = Get-MemGuardStatus -RootDir $RootDir
    if ($st.Running) {
        return "[ПРОПУСК] MemGuard уже работает в фоне (PID=$($st.PID))."
    }
    $paths = Get-MemGuardPaths -BaseDir $RootDir
    $null = Save-MemGuardConfig -RootDir $RootDir -ThresholdPct $ThresholdPct -IntervalSec $IntervalSec -CooldownSec $CooldownSec -ExcludeNames $st.ExcludeNames
    $argList = @(
        '-NoProfile', '-WindowStyle', 'Hidden', '-ExecutionPolicy', 'Bypass',
        '-File', "`"$($paths.ScriptPath)`"",
        '-MgRunLoop',
        '-MgThresholdPct', $ThresholdPct,
        '-MgIntervalSec', $IntervalSec,
        '-MgCooldownSec', $CooldownSec,
        '-MgBaseDir', "`"$($paths.RootDir)`""
    )
    $proc = Start-Process -FilePath 'powershell.exe' -ArgumentList $argList -WindowStyle Hidden -PassThru
    Start-Sleep -Milliseconds 300
    [System.IO.File]::WriteAllText($paths.PidFile, [string]$proc.Id)
    return "[OK] MemGuard запущен в фоне (PID=$($proc.Id), порог=${ThresholdPct}%, интервал=${IntervalSec}с)."
}

function Stop-MemGuardBackground {
    param([string]$RootDir)
    $paths = Get-MemGuardPaths -BaseDir $RootDir
    $st = Get-MemGuardStatus -RootDir $RootDir
    if ($st.Running -and $st.PID) {
        Stop-Process -Id $st.PID -Force -ErrorAction SilentlyContinue
    }
    if (Test-Path -LiteralPath $paths.PidFile) {
        Remove-Item -LiteralPath $paths.PidFile -Force -ErrorAction SilentlyContinue
    }
    if ($st.Running) {
        return "[OK] Фоновый MemGuard остановлен (PID=$($st.PID))."
    }
    return '[OK] MemGuard не был запущен (PID-файл очищен).'
}

function Set-MemGuardAutostart {
    param(
        [string]$RootDir,
        [bool]$Enable
    )
    $paths = Get-MemGuardPaths -BaseDir $RootDir
    if (-not $Enable) {
        $existing = Get-ScheduledTask -TaskName $script:MemGuardTaskName -ErrorAction SilentlyContinue
        if ($existing) {
            Unregister-ScheduledTask -TaskName $script:MemGuardTaskName -Confirm:$false -ErrorAction Stop
        }
        return '[OK] Автозапуск MemGuard удалён из Планировщика.'
    }
    $cfg = Get-MemGuardConfig -RootDir $RootDir
    $args = "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$($paths.ScriptPath)`" -MgRunLoop -MgThresholdPct $($cfg.ThresholdPct) -MgIntervalSec $($cfg.IntervalSec) -MgCooldownSec $($cfg.CooldownSec) -MgBaseDir `"$($paths.RootDir)`""
    $action = New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $args
    $trigger = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
    $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero)
    Register-ScheduledTask -TaskName $script:MemGuardTaskName -Action $action -Trigger $trigger -Settings $settings -Force -ErrorAction Stop | Out-Null
    return "[OK] Автозапуск MemGuard добавлен (порог=$($cfg.ThresholdPct)%, интервал=$($cfg.IntervalSec)с)."
}

# Loop entry point when launched with -MgRunLoop (detached background or foreground console)
if ($MgRunLoop) {
    $paths = Get-MemGuardPaths -BaseDir $MgBaseDir
    $cfg = Get-MemGuardConfig -RootDir $paths.RootDir
    $th = if ($PSBoundParameters.ContainsKey('MgThresholdPct')) { $MgThresholdPct } else { [int]$cfg.ThresholdPct }
    $iv = if ($PSBoundParameters.ContainsKey('MgIntervalSec')) { $MgIntervalSec } else { [int]$cfg.IntervalSec }
    $cd = if ($PSBoundParameters.ContainsKey('MgCooldownSec')) { $MgCooldownSec } else { [int]$cfg.CooldownSec }
    $excl = @($cfg.ExcludeNames)

    [System.IO.File]::WriteAllText($paths.PidFile, [string]$PID)
    $lastTrim = [datetime]::MinValue

    function Write-MgLog([string]$Msg) {
        $line = "[{0}] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Msg
        if ((Test-Path -LiteralPath $paths.LogFile) -and (Get-Item -LiteralPath $paths.LogFile).Length -gt 1MB) {
            Remove-Item -LiteralPath $paths.LogFile -Force -ErrorAction SilentlyContinue
        }
        Add-Content -LiteralPath $paths.LogFile -Value $line -Encoding UTF8 -ErrorAction SilentlyContinue
    }

    Write-MgLog "MemGuard started (PID=$PID, threshold=$th%, interval=${iv}s, cooldown=${cd}s)"
    try {
        while ($true) {
            $os = Get-CimInstance Win32_OperatingSystem
            $usedPct = [math]::Round((($os.TotalVisibleMemorySize - $os.FreePhysicalMemory) / $os.TotalVisibleMemorySize) * 100, 1)
            $elapsed = ((Get-Date) - $lastTrim).TotalSeconds
            if ($usedPct -ge $th -and $elapsed -ge $cd) {
                $r = Invoke-MemGuardTrim -ExcludeNames $excl
                $lastTrim = Get-Date
                Write-MgLog "RAM $usedPct% >= $th% -> trimmed $($r.TrimmedCount) procs, freed $($r.FreedMB) MB (now $($r.UsedAfterPct)%, $($r.FreeAfterGB) GB free)"
            }
            Start-Sleep -Seconds $iv
        }
    } finally {
        Write-MgLog "MemGuard stopped (PID=$PID)"
    }
}
