#Requires -Version 5.1
<#
.SYNOPSIS
    WinPulse v1.1 — полная диагностика ПК (CPU, GPU, ОЗУ, диски, сеть, загрузка),
    безопасная выборочная оптимизация и откат параметров для Windows 10/11.
.PARAMETER DiagnoseOnly
    Запустить только безопасную диагностику (без изменений и меню).
.PARAMETER IncludeDismCheck
    Включить быструю проверку DISM /CheckHealth в диагностику (нужны права администратора).
.PARAMETER ExportReport
    Автоматически сохранить текстовый отчёт в папку reports\.
#>
[CmdletBinding()]
param(
    [switch]$DiagnoseOnly,
    [switch]$IncludeDismCheck,
    [switch]$ExportReport
)

$ErrorActionPreference = 'Continue'
$ProgressPreference = 'SilentlyContinue'
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch { }

$script:RootDir = if ($PSScriptRoot) { $PSScriptRoot } else { Split-Path -Parent $MyInvocation.MyCommand.Path }
. (Join-Path $script:RootDir 'modules\Snapshot.ps1')
. (Join-Path $script:RootDir 'modules\Diagnostics.ps1')
. (Join-Path $script:RootDir 'modules\Optimizations.ps1')

$script:IsAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
$script:CurrentDiag = $null
$script:RebootNeeded = $false

function Write-Banner {
    if (-not $DiagnoseOnly) { try { Clear-Host } catch { } }
    Write-Host ''
    Write-Host '  ╔══════════════════════════════════════════════════════════════╗' -ForegroundColor DarkCyan
    Write-Host '  ║  WinPulse  v1.1  —  Диагностика, оптимизация и откат ПК      ║' -ForegroundColor Cyan
    Write-Host '  ║  CPU • GPU • ОЗУ • Диски • Сеть  |  Windows 10 / 11          ║' -ForegroundColor DarkGray
    Write-Host '  ╚══════════════════════════════════════════════════════════════╝' -ForegroundColor DarkCyan
    if (-not $script:IsAdmin) {
        Write-Host '  [!] Запущено БЕЗ прав администратора: диагностика доступна, но часть' -ForegroundColor Yellow
        Write-Host '      проверок (SMART/DISM) и применение твиков потребуют запуска от админа.' -ForegroundColor Yellow
    }
    if ($script:RebootNeeded) {
        Write-Host '  [*] Были применены параметры, требующие перезагрузки ПК.' -ForegroundColor Magenta
    }
    Write-Host ''
}

function Write-Bar {
    param(
        [string]$Label,
        [double]$Percent,
        [string]$Suffix = ''
    )
    $p = [math]::Max(0, [math]::Min(100, $Percent))
    $width = 20
    $filled = [int][math]::Round(($p / 100) * $width)
    $bar = ('█' * $filled) + ('░' * ($width - $filled))
    $color = if ($p -ge 85) { 'Red' } elseif ($p -ge 70) { 'Yellow' } else { 'Green' }
    Write-Host ("  {0,-14} [{1}] {2,5:N1}%  {3}" -f $Label, $bar, $p, $Suffix) -ForegroundColor $color
}

function Show-DiagnosticsSummary {
    param($Diag)
    $scoreColor = if ($Diag.HealthScore -ge 80) { 'Green' } elseif ($Diag.HealthScore -ge 55) { 'Yellow' } else { 'Red' }
    Write-Host "  ── СВОДКА СИСТЕМЫ ($($Diag.Timestamp)) ────────────────────────────" -ForegroundColor DarkCyan
    Write-Host ("  Оценка ПК: {0}/100" -f $Diag.HealthScore) -ForegroundColor $scoreColor -NoNewline
    $pbText = if ($Diag.PendingRebootReasons.Count -gt 0) { "Ожидает перезагрузку ($($Diag.PendingRebootReasons -join ','))" } else { 'ок' }
    Write-Host ("   |   Аптайм: {0} ч   |   Перезагрузка: {1}" -f $Diag.UptimeHours, $pbText) -ForegroundColor Gray
    Write-Host "  ОС:    $($Diag.OS)  |  DISM: $($Diag.DismStatus)" -ForegroundColor Gray
    $lapText = if ($Diag.Board.IsLaptop -and $null -ne $Diag.Board.BatteryPct) { "  |  Батарея: $($Diag.Board.BatteryPct)%" } else { '' }
    $boardLine = ("$($Diag.Board.Manufacturer) $($Diag.Board.Product)").Trim()
    if ([string]::IsNullOrWhiteSpace($boardLine)) { $boardLine = 'n/a' }
    Write-Host "  Плата: $boardLine  |  BIOS: $($Diag.Board.BiosVersion) ($($Diag.Board.BiosDate))$lapText" -ForegroundColor DarkGray

    Write-Host ''
    Write-Host '  ── ПРОЦЕССОР (CPU) ────────────────────────────────────────────' -ForegroundColor DarkCyan
    Write-Host ("  {0}" -f $Diag.CPU.Name) -ForegroundColor White
    $virtText = if ($Diag.CPU.Virtualization) { 'ВКЛ' } else { 'ВЫКЛ' }
    Write-Host ("  Ядра/потоки: {0}/{1}  |  Частота: {2}/{3} МГц  |  L3: {4} МБ  |  Виртуализация: {5}" -f $Diag.CPU.Cores, $Diag.CPU.Threads, $Diag.CPU.CurrentMHz, $Diag.CPU.BaseMHz, $Diag.CPU.L3CacheMB, $virtText) -ForegroundColor Gray
    Write-Bar -Label 'CPU сейчас' -Percent $Diag.CPU.LoadPct
    if ($Diag.TopCpu.Count -gt 0) {
        $cTop = ($Diag.TopCpu | Where-Object { $_.CpuPct -gt 0 } | Select-Object -First 4 | ForEach-Object { "$($_.Name) $($_.CpuPct)%" }) -join ' | '
        if ($cTop) { Write-Host "  Топ CPU: $cTop" -ForegroundColor DarkGray }
    }

    Write-Host ''
    Write-Host '  ── ВИДЕОКАРТА (GPU) ───────────────────────────────────────────' -ForegroundColor DarkCyan
    if ($Diag.GPUs.Count -eq 0) {
        Write-Host '  (не обнаружена)' -ForegroundColor DarkGray
    } else {
        foreach ($g in $Diag.GPUs) {
            $hz = if ($null -ne $g.RefreshHz) { "$($g.RefreshHz) Гц" } else { 'n/a' }
            $gc = if ($g.IsBasicAdapter) { 'Red' } else { 'White' }
            Write-Host ("  • {0}  ({1} ГБ VRAM)  |  {2} @ {3}" -f $g.Name, $g.VramGB, $g.Resolution, $hz) -ForegroundColor $gc
            Write-Host ("    Драйвер: {0} ({1})  |  HAGS: {2}" -f $g.DriverVersion, $g.DriverDate, $Diag.HagsStatus) -ForegroundColor DarkGray
        }
    }

    Write-Host ''
    Write-Host '  ── ОПЕРАТИВНАЯ ПАМЯТЬ (ОЗУ) ───────────────────────────────────' -ForegroundColor DarkCyan
    $mcText = if ($null -eq $Diag.MemoryCompression) { 'n/a' } elseif ($Diag.MemoryCompression) { 'ВКЛ' } else { 'ВЫКЛ' }
    Write-Bar -Label 'ОЗУ занято' -Percent $Diag.UsedRamPct -Suffix "($($Diag.FreeRamGB) ГБ свободно из $($Diag.TotalRamGB) ГБ, сжатие=$mcText)"
    if ($Diag.RamSticks.Count -gt 0) {
        $slotsText = if ($Diag.RamTotalSlots -gt 0) { "$($Diag.RamSticks.Count)/$($Diag.RamTotalSlots) слотов" } else { "$($Diag.RamSticks.Count) планок" }
        $chText = if ($Diag.RamTotalSlots -ge 2 -and $Diag.RamSticks.Count -eq 1) { ' [ОДНОКАНАЛ!]' } elseif ($Diag.RamSticks.Count -ge 2) { ' [многоканал]' } else { '' }
        Write-Host "  Модули: $slotsText$chText" -ForegroundColor $(if ($chText -like '*ОДНОКАНАЛ*') { 'Yellow' } else { 'Gray' })
        foreach ($st in $Diag.RamSticks) {
            Write-Host ("    • {0}: {1} ГБ {2}  |  {3} МГц (номинал {4} МГц)  {5}" -f $st.Slot, $st.SizeGB, $st.Type, $st.ActualMHz, $st.RatedMHz, $st.Manufacturer) -ForegroundColor DarkGray
        }
    }
    if ($Diag.Pagefiles.Count -gt 0) {
        $pfMode = if ($Diag.AutoPagefile) { 'авто' } else { 'фикс.' }
        foreach ($pf in $Diag.Pagefiles) {
            Write-Host ("  Подкачка ({0}, {1}): выделено {2} МБ, сейчас {3} МБ, пик {4} МБ" -f $pf.Name, $pfMode, $pf.AllocatedMB, $pf.CurrentUsageMB, $pf.PeakUsageMB) -ForegroundColor DarkGray
        }
    }
    if ($Diag.TopRam.Count -gt 0) {
        $rTop = ($Diag.TopRam | Select-Object -First 4 | ForEach-Object { "$($_.Name) $($_.RAM_MB)МБ" }) -join ' | '
        Write-Host "  Топ ОЗУ: $rTop" -ForegroundColor DarkGray
    }

    Write-Host ''
    Write-Host '  ── ДИСКИ, SMART И МЕСТО ───────────────────────────────────────' -ForegroundColor DarkCyan
    foreach ($v in $Diag.Volumes) {
        $usedPct = 100 - $v.FreePct
        Write-Bar -Label "Диск $($v.DriveLetter):" -Percent $usedPct -Suffix "($($v.FreeGB) ГБ свободно из $($v.SizeGB) ГБ)"
    }
    foreach ($d in $Diag.Disks) {
        $temp = if ($null -ne $d.Temperature) { "$($d.Temperature)C" } else { 'n/a' }
        $hrs  = if ($null -ne $d.PowerOnHours) { "$($d.PowerOnHours)ч" } else { 'n/a' }
        $lat  = if ($null -ne $d.ReadLatencyMaxMs) { "R=$($d.ReadLatencyMaxMs)/W=$($d.WriteLatencyMaxMs)/F=$($d.FlushLatencyMaxMs) мс" } else { 'n/a' }
        $hc   = if ($d.HealthStatus -eq 'Healthy') { 'Green' } else { 'Red' }
        Write-Host ("  • {0} ({1}/{2}, {3} ГБ)  Health={4}  Temp={5}  Наработка={6}" -f $d.FriendlyName, $d.MediaType, $d.BusType, $d.SizeGB, $d.HealthStatus, $temp, $hrs) -ForegroundColor $hc
        Write-Host ("    Макс. задержки: {0}" -f $lat) -ForegroundColor DarkGray
    }
    if ($Diag.DiskPerfSamples.Count -gt 0) {
        foreach ($dp in $Diag.DiskPerfSamples) {
            $dc = if ($dp.DiskTimePct -ge 85) { 'Yellow' } else { 'DarkGray' }
            Write-Host ("  Активность {0} сейчас: {1}% (очередь {2}, R={3} / W={4} МБ/с)" -f $dp.Name, $dp.DiskTimePct, $dp.QueueLen, $dp.ReadMBs, $dp.WriteMBs) -ForegroundColor $dc
        }
    }
    if ($Diag.NetAdapters.Count -gt 0) {
        Write-Host ''
        Write-Host '  ── СЕТЬ И ЗАГРУЗКА ────────────────────────────────────────────' -ForegroundColor DarkCyan
        foreach ($na in $Diag.NetAdapters) {
            Write-Host ("  Сеть: {0} ({1})  |  Линк: {2}" -f $na.Name, $na.Desc, $na.LinkSpeed) -ForegroundColor Gray
        }
    }
    if ($Diag.BootStats.Count -gt 0) {
        $b = $Diag.BootStats[0]
        if ($Diag.NetAdapters.Count -eq 0) {
            Write-Host ''
            Write-Host '  ── ЗАГРУЗКА WINDOWS ───────────────────────────────────────────' -ForegroundColor DarkCyan
        }
        Write-Host ("  Последний старт ({0}): всего {1} сек (до стола: {2} сек, после: {3} сек)" -f $b.Time, $b.BootSec, $b.MainSec, $b.PostSec) -ForegroundColor Gray
    }

    Write-Host ''
    Write-Host '  ── НАЙДЕННЫЕ ПРОБЛЕМЫ И СОВЕТЫ ────────────────────────────────' -ForegroundColor DarkCyan
    foreach ($f in $Diag.Findings) {
        $col = switch ($f.Severity) {
            'CRIT' { 'Red' }
            'WARN' { 'Yellow' }
            'INFO' { 'Cyan' }
            default { 'Green' }
        }
        $tag = switch ($f.Severity) {
            'CRIT' { '[КРИТ] ' }
            'WARN' { '[ВАЖНО]' }
            'INFO' { '[СОВЕТ]' }
            default { '[ОК]   ' }
        }
        $fixHint = if ($f.FixIds.Count -gt 0) { " -> авто-фикс: $($f.FixIds -join ', ')" } else { '' }
        Write-Host "  $tag [$($f.Area)] $($f.Message)$fixHint" -ForegroundColor $col
    }
    if ($Diag.RecommendedIds.Count -gt 0) {
        Write-Host ''
        Write-Host "  Безопасные авто-советы (можно применить одной кнопкой): $($Diag.RecommendedIds -join ', ')" -ForegroundColor Green
    }
    $manualOnly = @($Diag.SuggestedIds | Where-Object { $Diag.RecommendedIds -notcontains $_ })
    if ($manualOnly.Count -gt 0) {
        Write-Host "  Дополнительные интерактивные пункты (в ручном выборе): $($manualOnly -join ', ')" -ForegroundColor DarkGray
    }
    Write-Host ''
}

function Invoke-RunTweakBatch {
    param([string[]]$SelectedIds)
    if (-not $script:IsAdmin) {
        Write-Host '  [!] Для применения оптимизаций перезапустите WinPulse от имени администратора.' -ForegroundColor Red
        Read-Host '  Нажмите Enter'
        return
    }
    if ($SelectedIds.Count -eq 0) {
        Write-Host '  Нет пунктов для применения.' -ForegroundColor Yellow
        Read-Host '  Нажмите Enter'
        return
    }

    $tweaks = @(Get-WinPulseTweaks)
    Write-Host ''
    Write-Host "  Будут применены пункты: $($SelectedIds -join ', ')" -ForegroundColor Cyan
    $confirm = Read-Host '  Перед применением создастся JSON-снимок для отката. Продолжить? [y/N]'
    if ($confirm -notin @('y', 'Y', 'д', 'Д', 'yes')) { return }

    $label = "Auto before: $($SelectedIds -join ',')"
    $snap = New-WinPulseSnapshot -RootDir $script:RootDir -Label $label
    Write-Host "  [БЭКАП] Снимок параметров сохранён: $($snap.FileName)" -ForegroundColor Green

    $rpAns = Read-Host '  Также попытаться создать точку восстановления Windows? [y/N]'
    if ($rpAns -in @('y', 'Y', 'д', 'Д', 'yes')) {
        $rp = New-WindowsRestorePointSafe -Description "WinPulse before $($SelectedIds -join ',')"
        Write-Host "  [ВОССТ.] $($rp.Message)" -ForegroundColor $(if ($rp.Success) { 'Green' } else { 'Yellow' })
    }

    Write-Host ''
    foreach ($id in $SelectedIds) {
        $tw = $tweaks | Where-Object { $_.Id -eq $id } | Select-Object -First 1
        if (-not $tw) { continue }
        Write-Host "  >>> [$id] $($tw.Name)" -ForegroundColor Cyan
        try {
            $res = Invoke-WinPulseTweak -Id $id -Diag $script:CurrentDiag
            Write-Host "      $res" -ForegroundColor $(if ($res -like '[OK]*') { 'Green' } elseif ($res -like '[ОШИБКА]*') { 'Red' } else { 'Yellow' })
            if ($tw.Reboot -and $res -like '[OK]*') { $script:RebootNeeded = $true }
        } catch {
            Write-Host "      [ОШИБКА] $($_.Exception.Message)" -ForegroundColor Red
        }
    }

    Write-Host ''
    Write-Host '  Готово! Вернуть прежние значения можно в меню «Снимки и откат».' -ForegroundColor Green
    if ($script:RebootNeeded) {
        Write-Host '  Рекомендуется перезагрузить компьютер, чтобы изменения полностью вступили в силу.' -ForegroundColor Magenta
    }
    Read-Host '  Нажмите Enter'
}

function Invoke-ApplyTweaksMenu {
    if (-not $script:IsAdmin) {
        Write-Host '  [!] Для применения оптимизаций перезапустите WinPulse от имени администратора.' -ForegroundColor Red
        Read-Host '  Нажмите Enter'
        return
    }
    if ($null -eq $script:CurrentDiag) {
        Write-Host '  Сначала выполняется диагностика...' -ForegroundColor Yellow
        $script:CurrentDiag = Invoke-WinPulseDiagnostics
    }

    $tweaks = @(Get-WinPulseTweaks)
    $recSet = @($script:CurrentDiag.RecommendedIds)
    $sugSet = @($script:CurrentDiag.SuggestedIds)

    Write-Banner
    Write-Host '  ── ВЫБОР ОПТИМИЗАЦИЙ (каждая обратима через снимок) ──────────' -ForegroundColor DarkCyan
    $lastCat = ''
    foreach ($t in $tweaks) {
        if ($t.Category -ne $lastCat) {
            Write-Host ''
            Write-Host "  [$($t.Category)]" -ForegroundColor White
            $lastCat = $t.Category
        }
        $isRec = $recSet -contains $t.Id
        $isSug = $sugSet -contains $t.Id
        $tag = if ($isRec) { ' ★АВТО-РЕК' } elseif ($isSug) { ' •СОВЕТ' } else { '' }
        $riskCol = if ($t.Risk -eq 'БЕЗОПАСНО') { 'Green' } else { 'Yellow' }
        $rbTag = if ($t.Reboot) { ' (перезагрузка)' } else { '' }
        Write-Host ("  {0,-3}" -f $t.Id) -NoNewline -ForegroundColor Cyan
        Write-Host (" [{0}]" -f $t.Risk) -NoNewline -ForegroundColor $riskCol
        Write-Host (" {0}{1}{2}" -f $t.Name, $rbTag, $tag) -ForegroundColor $(if ($isRec) { 'Green' } elseif ($isSug) { 'Yellow' } else { 'Gray' })
        Write-Host ("      {0}" -f $t.Desc) -ForegroundColor DarkGray
    }

    Write-Host ''
    Write-Host '  Введите ID через запятую (пример: D1,D2,D3,R4,P4,G1)' -ForegroundColor White
    Write-Host '  Или: R = все ★АВТО-РЕК  |  S = базовый безопасный набор  |  0 = назад' -ForegroundColor DarkGray
    $raw = Read-Host '  Ваш выбор'
    if ([string]::IsNullOrWhiteSpace($raw) -or $raw.Trim() -eq '0') { return }

    $selectedIds = @()
    $trimmed = $raw.Trim().ToUpperInvariant()
    if ($trimmed -eq 'R') {
        $selectedIds = @($recSet)
    } elseif ($trimmed -eq 'S') {
        $selectedIds = @('D1', 'D2', 'D3', 'D4', 'D5', 'R4', 'P1', 'P2', 'P3', 'P4', 'P6')
    } else {
        $tokens = @($trimmed -split '[,\s;]+' | Where-Object { $_ })
        $validIds = @($tweaks | ForEach-Object { $_.Id })
        foreach ($tok in $tokens) {
            if ($validIds -contains $tok) { $selectedIds += $tok }
            else { Write-Host "  [!] Неизвестный ID пропущен: $tok" -ForegroundColor Yellow }
        }
        $selectedIds = @($selectedIds | Select-Object -Unique)
    }

    Invoke-RunTweakBatch -SelectedIds $selectedIds
}

function Invoke-PostDiagnosticsActions {
    while ($true) {
        Write-Host '  ── ЧТО ДЕЛАЕМ ДАЛЬШЕ? ─────────────────────────────────────────' -ForegroundColor DarkCyan
        if ($script:CurrentDiag.RecommendedIds.Count -gt 0) {
            Write-Host ("  [A] Применить ВСЕ безопасные советы ({0})" -f ($script:CurrentDiag.RecommendedIds -join ', ')) -ForegroundColor Green
        } else {
            Write-Host '  [A] Безопасных авто-советов нет — система уже хорошо настроена' -ForegroundColor DarkGray
        }
        Write-Host '  [C] Выбрать вручную, какие пункты применить (вкл. ОЗУ/GPU/Автозагрузку/DISM)'
        Write-Host '  [S] Сохранить полный отчёт в файл (reports\)'
        Write-Host '  [M] Вернуться в главное меню'
        Write-Host '  [Q] Выйти из программы'
        Write-Host ''
        $act = (Read-Host '  Ваш выбор').Trim().ToUpperInvariant()

        switch ($act) {
            'A' {
                if ($script:CurrentDiag.RecommendedIds.Count -gt 0) {
                    Invoke-RunTweakBatch -SelectedIds @($script:CurrentDiag.RecommendedIds)
                } else {
                    Write-Host '  Нечего автоматически применять.' -ForegroundColor Green
                    Read-Host '  Нажмите Enter'
                }
                return
            }
            'C' {
                Invoke-ApplyTweaksMenu
                return
            }
            'S' {
                $p = Export-WinPulseReport -Diag $script:CurrentDiag -RootDir $script:RootDir
                Write-Host "  [OK] Отчёт сохранён: $p" -ForegroundColor Green
                Write-Host ''
            }
            'M' { return }
            '0' { return }
            'Q' {
                Write-Host ''
                Write-Host '  Пока!' -ForegroundColor DarkGray
                exit 0
            }
        }
    }
}

function Invoke-BackupMenu {
    while ($true) {
        Write-Banner
        Write-Host '  ── СНИМКИ ПАРАМЕТРОВ И ВОССТАНОВЛЕНИЕ ─────────────────────────' -ForegroundColor DarkCyan
        $snaps = @(Get-WinPulseSnapshots -RootDir $script:RootDir)
        Write-Host "  Найдено локальных JSON-снимков: $($snaps.Count)  (папка: backups\)" -ForegroundColor Gray
        Write-Host ''
        Write-Host '  [1] Создать снимок параметров сейчас (JSON + по желанию точка Windows)'
        Write-Host '  [2] Создать только точку восстановления Windows (Checkpoint-Computer)'
        Write-Host '  [3] Посмотреть список снимков и сравнить с текущими настройками (Diff)'
        Write-Host '  [4] Откатить параметры к выбранному снимку (всё или по категориям)'
        Write-Host '  [5] Открыть «Восстановление системы» Windows (rstrui.exe)'
        Write-Host '  [0] Назад'
        Write-Host ''
        $c = Read-Host '  Выбор'

        switch ($c) {
            '1' {
                $lbl = Read-Host '  Подпись снимка (Enter = по умолчанию)'
                if ([string]::IsNullOrWhiteSpace($lbl)) { $lbl = 'Ручной снимок' }
                $s = New-WinPulseSnapshot -RootDir $script:RootDir -Label $lbl
                Write-Host "  [OK] Сохранено: $($s.Path)" -ForegroundColor Green
                if ($script:IsAdmin) {
                    $rpAns = Read-Host '  Создать также точку восстановления Windows? [y/N]'
                    if ($rpAns -in @('y', 'Y', 'д', 'Д', 'yes')) {
                        $rp = New-WindowsRestorePointSafe -Description "WinPulse: $lbl"
                        Write-Host "  $($rp.Message)" -ForegroundColor $(if ($rp.Success) { 'Green' } else { 'Yellow' })
                    }
                }
                Read-Host '  Нажмите Enter'
            }
            '2' {
                if (-not $script:IsAdmin) {
                    Write-Host '  [!] Нужны права администратора.' -ForegroundColor Red
                } else {
                    $lbl = Read-Host '  Описание точки (Enter = авто)'
                    if ([string]::IsNullOrWhiteSpace($lbl)) { $lbl = "WinPulse $(Get-Date -Format 'yyyy-MM-dd HH:mm')" }
                    $rp = New-WindowsRestorePointSafe -Description $lbl
                    Write-Host "  $($rp.Message)" -ForegroundColor $(if ($rp.Success) { 'Green' } else { 'Yellow' })
                }
                Read-Host '  Нажмите Enter'
            }
            '3' {
                if ($snaps.Count -eq 0) {
                    Write-Host '  Снимков пока нет.' -ForegroundColor Yellow
                } else {
                    for ($i = 0; $i -lt $snaps.Count; $i++) {
                        Write-Host ("  [{0}] {1} | {2} | {3}" -f ($i + 1), $snaps[$i].CreatedAt, $snaps[$i].FileName, $snaps[$i].Label) -ForegroundColor Cyan
                    }
                    $pick = Read-Host '  Номер снимка для сравнения (Enter = отмена)'
                    $idx = 0
                    if ([int]::TryParse($pick, [ref]$idx) -and $idx -ge 1 -and $idx -le $snaps.Count) {
                        $diffs = @(Compare-WinPulseSnapshot -SnapshotData $snaps[$idx - 1].Data)
                        Write-Host ''
                        if ($diffs.Count -eq 0) {
                            Write-Host '  Отличий нет — все параметры совпадают со снимком.' -ForegroundColor Green
                        } else {
                            Write-Host "  Найдено отличий: $($diffs.Count)" -ForegroundColor Yellow
                            $diffs | Format-Table -AutoSize | Out-String | ForEach-Object { Write-Host $_ -ForegroundColor Gray }
                        }
                    }
                }
                Read-Host '  Нажмите Enter'
            }
            '4' {
                if (-not $script:IsAdmin) {
                    Write-Host '  [!] Для отката параметров нужны права администратора.' -ForegroundColor Red
                    Read-Host '  Нажмите Enter'
                    continue
                }
                if ($snaps.Count -eq 0) {
                    Write-Host '  Снимков для отката пока нет.' -ForegroundColor Yellow
                    Read-Host '  Нажмите Enter'
                    continue
                }
                for ($i = 0; $i -lt $snaps.Count; $i++) {
                    Write-Host ("  [{0}] {1} | {2} | {3}" -f ($i + 1), $snaps[$i].CreatedAt, $snaps[$i].FileName, $snaps[$i].Label) -ForegroundColor Cyan
                }
                $pick = Read-Host '  Номер снимка для отката (Enter = отмена)'
                $idx = 0
                if (-not ([int]::TryParse($pick, [ref]$idx) -and $idx -ge 1 -and $idx -le $snaps.Count)) { continue }
                $chosen = $snaps[$idx - 1]
                Write-Host ''
                Write-Host '  Что вернуть?' -ForegroundColor White
                Write-Host '  [1] Всё целиком (службы, реестр, автозагрузка, питание, диск, Defender, память)'
                Write-Host '  [2] Выборочно (через запятую: Services,Registry,Startup,Power,Fsutil,Defender,Memory)'
                $mode = Read-Host '  Выбор'
                $cats = @('ALL')
                if ($mode -eq '2') {
                    $catRaw = Read-Host '  Категории'
                    $cats = @($catRaw -split '[,\s]+' | Where-Object { $_ })
                    if ($cats.Count -eq 0) { continue }
                } elseif ($mode -ne '1') { continue }

                $ok = Read-Host "  Точно откатить к '$($chosen.Label)' ($($chosen.CreatedAt))? [y/N]"
                if ($ok -notin @('y', 'Y', 'д', 'Д', 'yes')) { continue }

                $logs = @(Restore-WinPulseSnapshot -SnapshotData $chosen.Data -Categories $cats)
                Write-Host ''
                foreach ($line in $logs) {
                    Write-Host "  $line" -ForegroundColor $(if ($line -like '[OK]*') { 'Green' } else { 'Red' })
                }
                $script:RebootNeeded = $true
                Read-Host '  Нажмите Enter'
            }
            '5' {
                Start-Process -FilePath 'rstrui.exe'
                Write-Host '  Запущен мастер «Восстановление системы» Windows.' -ForegroundColor Green
                Read-Host '  Нажмите Enter'
            }
            '0' { return }
        }
    }
}

# Non-interactive mode
if ($DiagnoseOnly) {
    Write-Banner
    $diag = Invoke-WinPulseDiagnostics -IncludeDismCheck:$IncludeDismCheck
    Show-DiagnosticsSummary -Diag $diag
    if ($ExportReport) {
        $p = Export-WinPulseReport -Diag $diag -RootDir $script:RootDir
        Write-Host "  Отчёт сохранён: $p" -ForegroundColor Green
    }
    exit 0
}

# Interactive main loop
while ($true) {
    Write-Banner
    if ($null -ne $script:CurrentDiag) {
        $critCount = @($script:CurrentDiag.Findings | Where-Object { $_.Severity -eq 'CRIT' }).Count
        $warnCount = @($script:CurrentDiag.Findings | Where-Object { $_.Severity -eq 'WARN' }).Count
        $infoCount = @($script:CurrentDiag.Findings | Where-Object { $_.Severity -eq 'INFO' }).Count
        Write-Host "  Последний скан ($($script:CurrentDiag.Timestamp)): Оценка=$($script:CurrentDiag.HealthScore)/100 | КРИТ=$critCount | ВАЖНО=$warnCount | СОВЕТ=$infoCount" -ForegroundColor Gray
        Write-Host ''
    }
    Write-Host '  [1] Полная диагностика ПК (CPU, GPU, ОЗУ, диски, сеть, загрузка, SMART)'
    Write-Host '  [2] Полная диагностика + проверка DISM /CheckHealth'
    Write-Host '  [3] Выбрать и применить оптимизации (авто-снимок перед стартом)'
    Write-Host '  [4] Снимки параметров, точка восстановления и откат'
    Write-Host '  [5] Сохранить текстовый отчёт диагностики (reports\)'
    Write-Host '  [0] Выход'
    Write-Host ''
    $choice = Read-Host '  Выберите действие'

    switch ($choice) {
        '1' {
            Write-Banner
            $script:CurrentDiag = Invoke-WinPulseDiagnostics
            Write-Host ''
            Show-DiagnosticsSummary -Diag $script:CurrentDiag
            Invoke-PostDiagnosticsActions
        }
        '2' {
            Write-Banner
            $script:CurrentDiag = Invoke-WinPulseDiagnostics -IncludeDismCheck
            Write-Host ''
            Show-DiagnosticsSummary -Diag $script:CurrentDiag
            Invoke-PostDiagnosticsActions
        }
        '3' {
            Invoke-ApplyTweaksMenu
        }
        '4' {
            Invoke-BackupMenu
        }
        '5' {
            if ($null -eq $script:CurrentDiag) {
                $script:CurrentDiag = Invoke-WinPulseDiagnostics
            }
            $p = Export-WinPulseReport -Diag $script:CurrentDiag -RootDir $script:RootDir
            Write-Host "  [OK] Отчёт сохранён: $p" -ForegroundColor Green
            Read-Host '  Нажмите Enter'
        }
        '0' {
            Write-Host ''
            Write-Host '  Пока!' -ForegroundColor DarkGray
            exit 0
        }
    }
}
