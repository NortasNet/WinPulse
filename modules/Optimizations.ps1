# WinPulse - Safe & Reversible Optimizations Catalog
# Every change is backed up in JSON snapshot before execution (see Snapshot.ps1).

Set-StrictMode -Version Latest

function Get-WinPulseTweaks {
    return @(
        # --- DISK / SSD / HDD ---
        [pscustomobject]@{ Id = 'D1'; Category = 'Диск / SSD / HDD'; Risk = 'БЕЗОПАСНО'; Reboot = $false; Name = 'ReTrim на всех SSD'; Desc = 'Отправляет команду TRIM (Optimize-Volume -ReTrim) на все SSD-тома для восстановления скорости записи.' }
        [pscustomobject]@{ Id = 'D2'; Category = 'Диск / SSD / HDD'; Risk = 'БЕЗОПАСНО'; Reboot = $false; Name = 'Отключить LastAccess (DisableLastAccess=1)'; Desc = 'Убирает лишнюю перезапись метаданных времени доступа при каждом чтении файла.' }
        [pscustomobject]@{ Id = 'D3'; Category = 'Диск / SSD / HDD'; Risk = 'БЕЗОПАСНО'; Reboot = $true;  Name = 'Отключить SysMain (Superfetch)'; Desc = 'Останавливает и отключает службу предзагрузки (уменьшает скачки I/O на SSD, особенно DRAM-less).' }
        [pscustomobject]@{ Id = 'D4'; Category = 'Диск / SSD / HDD'; Risk = 'БЕЗОПАСНО'; Reboot = $false; Name = 'Запретить засыпание HDD (от сети)'; Desc = 'Устанавливает таймаут отключения дисков AC=0, чтобы HDD не парковался и не фризил при пробуждении.' }
        [pscustomobject]@{ Id = 'D5'; Category = 'Диск / SSD / HDD'; Risk = 'БЕЗОПАСНО'; Reboot = $true;  Name = 'Отключить «Быстрый запуск» (Fast Startup)'; Desc = 'Выключает HiberbootEnabled=0 для чистой загрузки Windows без зависших состояний драйверов.' }
        [pscustomobject]@{ Id = 'D6'; Category = 'Диск / SSD / HDD'; Risk = 'СРЕДНЕ';    Reboot = $false; Name = 'Отключить гибернацию (powercfg /h off)'; Desc = 'Удаляет hiberfil.sys и освобождает место на C: (не включайте, если пользуетесь гибернацией!).' }
        [pscustomobject]@{ Id = 'D7'; Category = 'Диск / SSD / HDD'; Risk = 'БЕЗОПАСНО'; Reboot = $false; Name = 'Анализ и дефрагментация только HDD'; Desc = 'Проверяет фрагментацию HDD и запускает дефрагментацию лишь если она >10% (SSD никогда не дефрагментирует!).' }
        [pscustomobject]@{ Id = 'D8'; Category = 'Диск / SSD / HDD'; Risk = 'БЕЗОПАСНО'; Reboot = $false; Name = 'Безопасная очистка временных файлов'; Desc = 'Чистит %TEMP%, C:\Windows\Temp и кэш загруженных обновлений SoftwareDistribution\Download.' }

        # --- RAM / STARTUP ---
        [pscustomobject]@{ Id = 'R1'; Category = 'ОЗУ и автозагрузка'; Risk = 'СРЕДНЕ';    Reboot = $true;  Name = 'Переключить Memory Compression'; Desc = 'На ПК с 32+ ГБ ОЗУ можно выключить сжатие памяти ради CPU; на 8–16 ГБ лучше держать включённым.' }
        [pscustomobject]@{ Id = 'R2'; Category = 'ОЗУ и автозагрузка'; Risk = 'СРЕДНЕ';    Reboot = $true;  Name = 'Настройка файла подкачки (Pagefile)'; Desc = 'Интерактивно: автоуправление Windows или фиксированный размер на системном диске без рывков ресайза.' }
        [pscustomobject]@{ Id = 'R3'; Category = 'ОЗУ и автозагрузка'; Risk = 'БЕЗОПАСНО'; Reboot = $false; Name = 'Мягкая разгрузка рабочих наборов ОЗУ'; Desc = 'Вызывает EmptyWorkingSet для фоновых процессов (эффект временный — честно без магии).' }
        [pscustomobject]@{ Id = 'R4'; Category = 'ОЗУ и автозагрузка'; Risk = 'БЕЗОПАСНО'; Reboot = $true;  Name = 'Отключить автозапуск/фоновый режим Edge'; Desc = 'StartupBoostEnabled=0, BackgroundModeEnabled=0 и удаление MicrosoftEdgeAutoLaunch (Edge продолжит работать).' }
        [pscustomobject]@{ Id = 'R5'; Category = 'ОЗУ и автозагрузка'; Risk = 'БЕЗОПАСНО'; Reboot = $false; Name = 'Менеджер автозагрузки (выборочно)'; Desc = 'Показывает список Run-записей — выбранные сохраняются в бэкап и отключаются с возможностью возврата.' }

        # --- CPU / POWER / RESPONSIVENESS ---
        [pscustomobject]@{ Id = 'P1'; Category = 'Питание и отклик'; Risk = 'БЕЗОПАСНО'; Reboot = $false; Name = 'Схема питания «Высокая производительность»'; Desc = 'Активирует стандартную схему High Performance (старый GUID сохраняется в снимок).' }
        [pscustomobject]@{ Id = 'P2'; Category = 'Питание и отклик'; Risk = 'БЕЗОПАСНО'; Reboot = $false; Name = 'Отключить PCIe ASPM (энергосбережение шины)'; Desc = 'Снимает задержки и микрофризы NVMe/PCIe-контроллеров при выходе из энергосбережения.' }
        [pscustomobject]@{ Id = 'P3'; Category = 'Питание и отклик'; Risk = 'БЕЗОПАСНО'; Reboot = $false; Name = 'Отключить телеметрию DiagTrack и WerSvc'; Desc = 'Останавливает службы сбора телеметрии и отчётов об ошибках (меньше фонового I/O).' }
        [pscustomobject]@{ Id = 'P4'; Category = 'Питание и отклик'; Risk = 'БЕЗОПАСНО'; Reboot = $false; Name = 'Умерить фоновый скан Defender (CPU=20%)'; Desc = 'Защита в реальном времени остаётся 100% включённой, но фоновые проверки меньше тормозят ПК.' }
        [pscustomobject]@{ Id = 'P5'; Category = 'Питание и отклик'; Risk = 'БЕЗОПАСНО'; Reboot = $true;  Name = 'Отклик интерфейса (прозрачность + меню)'; Desc = 'Выключает прозрачность и ставит MenuShowDelay=100 мс для более резкого отклика окон.' }
        [pscustomobject]@{ Id = 'P6'; Category = 'Питание и отклик'; Risk = 'БЕЗОПАСНО'; Reboot = $true;  Name = 'Отключить фоновую запись Game DVR'; Desc = 'Отключает AppCaptureEnabled и политику AllowGameDVR для ровного FPS и меньшей нагрузки на диск.' }
        [pscustomobject]@{ Id = 'P7'; Category = 'Питание и отклик'; Risk = 'БЕЗОПАСНО'; Reboot = $false; Name = 'Завершить очередь .NET (ngen)'; Desc = 'Сразу докомпилирует очередь сборок, чтобы mscorsvw.exe не тормозил загрузку Windows.' }

        # --- GPU ---
        [pscustomobject]@{ Id = 'G1'; Category = 'Видеокарта (GPU)'; Risk = 'СРЕДНЕ'; Reboot = $true; Name = 'Аппаратное планирование GPU (HAGS)'; Desc = 'Переключает HwSchMode (2=ВКЛ / 1=ВЫКЛ): часто снижает задержки и нагрузку CPU в играх (нужна перезагрузка).' }

        # --- REPAIR ---
        [pscustomobject]@{ Id = 'S1'; Category = 'Ремонт системы'; Risk = 'БЕЗОПАСНО'; Reboot = $false; Name = 'Быстрая проверка DISM (/CheckHealth)'; Desc = 'Только чтение (~2 сек): проверяет, не повреждено ли хранилище компонентов Windows.' }
        [pscustomobject]@{ Id = 'S2'; Category = 'Ремонт системы'; Risk = 'СРЕДНЕ';    Reboot = $true;  Name = 'Восстановление DISM + SFC (живой вывод)'; Desc = 'Запускает DISM /RestoreHealth и sfc /scannow с живыми процентами (может занять 10–30 мин).' }
    )
}

function Invoke-EmptyWorkingSetSafe {
    $code = @'
using System;
using System.Runtime.InteropServices;
public static class WinPulseMem {
    [DllImport("psapi.dll", SetLastError = true)]
    public static extern bool EmptyWorkingSet(IntPtr hProcess);
}
'@
    if (-not ('WinPulseMem' -as [type])) {
        Add-Type -TypeDefinition $code -ErrorAction Stop
    }
    $before = (Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory
    $skip = @('System', 'Idle', 'Registry', 'Memory Compression', 'csrss', 'smss', 'lsass', 'wininit', 'services', 'dwm', 'audiodg', 'powershell', 'pwsh')
    $touched = 0
    foreach ($p in (Get-Process -ErrorAction SilentlyContinue)) {
        if ($skip -contains $p.ProcessName) { continue }
        try {
            if ($p.Handle -and [WinPulseMem]::EmptyWorkingSet($p.Handle)) {
                $touched++
            }
        } catch { }
    }
    Start-Sleep -Milliseconds 500
    $after = (Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory
    $deltaMB = [math]::Round(($after - $before) / 1024, 1)
    return "Обработано процессов: $touched | Освобождено (временно): $deltaMB МБ"
}

function Invoke-WinPulseTweak {
    param(
        [string]$Id,
        $Diag
    )
    switch ($Id) {
        'D1' {
            $ssdLetters = @()
            foreach ($pd in (Get-PhysicalDisk -ErrorAction SilentlyContinue | Where-Object { $_.MediaType -eq 'SSD' })) {
                foreach ($pt in (Get-Partition -DiskNumber ([uint32]$pd.DeviceId) -ErrorAction SilentlyContinue | Where-Object { $_.DriveLetter })) {
                    $ssdLetters += [string]$pt.DriveLetter
                }
            }
            $ssdLetters = @($ssdLetters | Select-Object -Unique)
            if ($ssdLetters.Count -eq 0) { return '[ПРОПУСК] SSD-тома не обнаружены.' }
            $msgs = @()
            foreach ($dl in $ssdLetters) {
                Optimize-Volume -DriveLetter $dl -ReTrim -ErrorAction Stop | Out-Null
                $msgs += "${dl}:"
            }
            return "[OK] ReTrim выполнен на SSD: $($msgs -join ', ')"
        }
        'D2' {
            fsutil behavior set DisableLastAccess 1 | Out-Null
            return '[OK] DisableLastAccess = 1 (обновление времени последнего доступа отключено).'
        }
        'D3' {
            Set-Service -Name 'SysMain' -StartupType Disabled -ErrorAction Stop
            Stop-Service -Name 'SysMain' -Force -ErrorAction SilentlyContinue
            return '[OK] Служба SysMain остановлена и отключена.'
        }
        'D4' {
            powercfg /change disk-timeout-ac 0 | Out-Null
            return '[OK] Таймаут отключения дисков от сети установлен в 0 (никогда не усыплять).'
        }
        'D5' {
            Set-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' -Name 'HiberbootEnabled' -Type DWord -Value 0 -ErrorAction Stop
            return '[OK] Быстрый запуск (HiberbootEnabled=0) отключён.'
        }
        'D6' {
            $ans = Read-Host '    Точно отключить гибернацию и удалить hiberfil.sys? [y/N]'
            if ($ans -notin @('y', 'Y', 'д', 'Д', 'yes')) { return '[ОТМЕНЕНО] Гибернация оставлена без изменений.' }
            powercfg /h off | Out-Null
            return '[OK] Гибернация отключена (powercfg /h off), hiberfil.sys удалён.'
        }
        'D7' {
            $hddLetters = @()
            foreach ($pd in (Get-PhysicalDisk -ErrorAction SilentlyContinue | Where-Object { $_.MediaType -eq 'HDD' })) {
                foreach ($pt in (Get-Partition -DiskNumber ([uint32]$pd.DeviceId) -ErrorAction SilentlyContinue | Where-Object { $_.DriveLetter })) {
                    $hddLetters += [string]$pt.DriveLetter
                }
            }
            $hddLetters = @($hddLetters | Select-Object -Unique)
            if ($hddLetters.Count -eq 0) { return '[ПРОПУСК] HDD-тома не обнаружены (SSD дефрагментировать нельзя).' }
            $res = @()
            foreach ($dl in $hddLetters) {
                Write-Host "    Анализ HDD ${dl}:..." -ForegroundColor DarkGray
                $an = (Optimize-Volume -DriveLetter $dl -Analyze -Verbose 4>&1 | Out-String)
                if ($an -match '(?:фрагментированного пространства|Total fragmented space)\s*=\s*(\d+)\s*%') {
                    $pct = [int]$matches[1]
                    if ($pct -gt 10) {
                        Write-Host "    Фрагментация $pct% — запускаю дефрагментацию ${dl}:..." -ForegroundColor Yellow
                        Optimize-Volume -DriveLetter $dl -Defrag -ErrorAction Stop | Out-Null
                        $res += "${dl}: дефрагментирован (было $pct%)"
                    } else {
                        $res += "${dl}: норма ($pct%, дефраг не нужен)"
                    }
                } else {
                    $res += "${dl}: проанализирован"
                }
            }
            return "[OK] $($res -join ' | ')"
        }
        'D8' {
            $targets = @(
                @{ Label = 'User TEMP'; Path = $env:TEMP }
                @{ Label = 'Windows Temp'; Path = 'C:\Windows\Temp' }
                @{ Label = 'Windows Update Cache'; Path = 'C:\Windows\SoftwareDistribution\Download' }
            )
            $totalBefore = [int64]0
            foreach ($t in $targets) { $totalBefore += Get-FolderSizeBytes -Path $t.Path }
            $mb = [math]::Round($totalBefore / 1MB, 1)
            $ans = Read-Host "    Будет очищено до $mb МБ (занятые системой файлы пропустятся). Продолжить? [y/N]"
            if ($ans -notin @('y', 'Y', 'д', 'Д', 'yes')) { return '[ОТМЕНЕНО] Очистка пропущена.' }

            $wuWasRunning = $false
            $wuSvc = Get-Service -Name 'wuauserv' -ErrorAction SilentlyContinue
            if ($wuSvc -and $wuSvc.Status -eq 'Running') {
                $wuWasRunning = $true
                Stop-Service -Name 'wuauserv' -Force -ErrorAction SilentlyContinue
            }
            foreach ($t in $targets) {
                if (Test-Path -LiteralPath $t.Path) {
                    Get-ChildItem -LiteralPath $t.Path -Force -ErrorAction SilentlyContinue | ForEach-Object {
                        Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue
                    }
                }
            }
            if ($wuWasRunning) { Start-Service -Name 'wuauserv' -ErrorAction SilentlyContinue }

            $totalAfter = [int64]0
            foreach ($t in $targets) { $totalAfter += Get-FolderSizeBytes -Path $t.Path }
            $freedMB = [math]::Round([math]::Max(0, $totalBefore - $totalAfter) / 1MB, 1)
            return "[OK] Очищено примерно $freedMB МБ временных файлов и кэша обновлений."
        }
        'R1' {
            $mm = Get-MMAgent -ErrorAction Stop
            $cur = [bool]$mm.MemoryCompression
            Write-Host "    Сейчас Memory Compression = $cur (ОЗУ: $($Diag.TotalRamGB) ГБ)." -ForegroundColor Cyan
            Write-Host "    Рекомендация: на 8–16 ГБ держать ВКЛ, на 32+ ГБ можно ВЫКЛ." -ForegroundColor DarkGray
            $ans = Read-Host "    Выберите действие: [1] Включить  [2] Выключить  [0] Пропустить"
            if ($ans -eq '1') {
                Enable-MMAgent -MemoryCompression -ErrorAction Stop | Out-Null
                return '[OK] Memory Compression ВКЛЮЧЕНО.'
            } elseif ($ans -eq '2') {
                Disable-MMAgent -MemoryCompression -ErrorAction Stop | Out-Null
                return '[OK] Memory Compression ВЫКЛЮЧЕНО (перезагрузите ПК).'
            }
            return '[ОТМЕНЕНО] Memory Compression без изменений.'
        }
        'R2' {
            $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction Stop
            Write-Host "    Текущий режим: AutomaticManagedPagefile = $($cs.AutomaticManagedPagefile)" -ForegroundColor Cyan
            foreach ($pf in $Diag.Pagefiles) {
                Write-Host "    $($pf.Name): выделено $($pf.AllocatedMB) МБ, сейчас $($pf.CurrentUsageMB) МБ, пик $($pf.PeakUsageMB) МБ" -ForegroundColor DarkGray
            }
            $recMB = if ($Diag.TotalRamGB -le 8) { 8192 } elseif ($Diag.TotalRamGB -le 16) { 4096 } else { 2048 }
            Write-Host "    [1] Автоуправление Windows (рекомендуется по умолчанию)"
            Write-Host "    [2] Фиксированный размер на C:\ ($recMB МБ min = max, без ресайза на SSD)"
            Write-Host "    [3] Задать свой фиксированный размер в МБ"
            Write-Host "    [0] Пропустить"
            $choice = Read-Host '    Выбор'
            if ($choice -eq '1') {
                Set-CimInstance -InputObject $cs -Property @{ AutomaticManagedPagefile = $true } -ErrorAction Stop | Out-Null
                return '[OK] Файл подкачки переведён на автоуправление Windows (нужна перезагрузка).'
            } elseif ($choice -in @('2', '3')) {
                $sizeMB = $recMB
                if ($choice -eq '3') {
                    $raw = Read-Host '    Размер в МБ (минимум 1024, максимум 32768)'
                    if (-not [int]::TryParse($raw, [ref]$sizeMB) -or $sizeMB -lt 1024 -or $sizeMB -gt 32768) {
                        return '[ОТМЕНЕНО] Некорректный размер файла подкачки.'
                    }
                }
                Set-CimInstance -InputObject $cs -Property @{ AutomaticManagedPagefile = $false } -ErrorAction Stop | Out-Null
                $pfPath = "$env:SystemDrive\pagefile.sys"
                $escaped = $pfPath.Replace('\', '\\')
                $existing = Get-CimInstance Win32_PageFileSetting -Filter "Name='$escaped'" -ErrorAction SilentlyContinue
                if ($existing) {
                    Set-CimInstance -InputObject $existing -Property @{ InitialSize = $sizeMB; MaximumSize = $sizeMB } -ErrorAction Stop | Out-Null
                } else {
                    New-CimInstance -ClassName Win32_PageFileSetting -Property @{ Name = $pfPath; InitialSize = $sizeMB; MaximumSize = $sizeMB } -ErrorAction Stop | Out-Null
                }
                return "[OK] Файл подкачки зафиксирован: $pfPath = $sizeMB МБ (нужна перезагрузка)."
            }
            return '[ОТМЕНЕНО] Файл подкачки без изменений.'
        }
        'R3' {
            $msg = Invoke-EmptyWorkingSetSafe
            return "[OK] $msg"
        }
        'R4' {
            $edgePol = 'HKLM:\SOFTWARE\Policies\Microsoft\Edge'
            if (-not (Test-Path -LiteralPath $edgePol)) { New-Item -Path $edgePol -Force | Out-Null }
            Set-ItemProperty -LiteralPath $edgePol -Name 'StartupBoostEnabled' -Type DWord -Value 0 -ErrorAction Stop
            Set-ItemProperty -LiteralPath $edgePol -Name 'BackgroundModeEnabled' -Type DWord -Value 0 -ErrorAction Stop
            $removed = 0
            foreach ($rp in @('HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run', 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run')) {
                if (-not (Test-Path -LiteralPath $rp)) { continue }
                $k = Get-Item -LiteralPath $rp -ErrorAction SilentlyContinue
                if (-not $k) { continue }
                foreach ($name in @($k.GetValueNames() | Where-Object { $_ -like 'MicrosoftEdgeAutoLaunch*' })) {
                    Remove-ItemProperty -LiteralPath $rp -Name $name -ErrorAction SilentlyContinue
                    $removed++
                }
            }
            return "[OK] Edge StartupBoost=0, BackgroundMode=0; удалено записей автозапуска: $removed."
        }
        'R5' {
            $entries = @(Get-StartupRunEntries)
            if ($entries.Count -eq 0) { return '[ПРОПУСК] В ветках Run нет записей автозагрузки.' }
            Write-Host ''
            for ($i = 0; $i -lt $entries.Count; $i++) {
                $e = $entries[$i]
                $hive = if ($e.Path -like 'HKCU:*') { 'HKCU' } else { 'HKLM' }
                Write-Host ("    [{0}] ({1}) {2} -> {3}" -f ($i + 1), $hive, $e.Name, $e.Value) -ForegroundColor Gray
            }
            $pick = Read-Host '    Номера для отключения через запятую (пусто = отмена; вернуть можно через откат снимка)'
            if ([string]::IsNullOrWhiteSpace($pick)) { return '[ОТМЕНЕНО] Автозагрузка без изменений.' }
            $done = @()
            foreach ($tok in ($pick -split '[,\s]+' | Where-Object { $_ })) {
                $idx = 0
                if ([int]::TryParse($tok, [ref]$idx) -and $idx -ge 1 -and $idx -le $entries.Count) {
                    $target = $entries[$idx - 1]
                    if ($target.Name -match 'SecurityHealth|Windows Defender') {
                        Write-Host "    [ЗАЩИТА] Пропущен критичный элемент: $($target.Name)" -ForegroundColor Yellow
                        continue
                    }
                    Remove-ItemProperty -LiteralPath $target.Path -Name $target.Name -ErrorAction Stop
                    $done += $target.Name
                }
            }
            if ($done.Count -eq 0) { return '[ОТМЕНЕНО] Ничего не отключено.' }
            return "[OK] Отключено из автозагрузки (есть в снимке для отката): $($done -join ', ')"
        }
        'P1' {
            powercfg /setactive 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c | Out-Null
            return '[OK] Активирована схема питания «Высокая производительность».'
        }
        'P2' {
            powercfg /setacvalueindex SCHEME_CURRENT SUB_PCIEXPRESS ASPM 0 | Out-Null
            powercfg /setactive SCHEME_CURRENT | Out-Null
            return '[OK] PCIe Link State Power Management (ASPM) = 0 (отключено).'
        }
        'P3' {
            $done = @()
            foreach ($sn in @('DiagTrack', 'WerSvc')) {
                $svc = Get-Service -Name $sn -ErrorAction SilentlyContinue
                if ($svc) {
                    Set-Service -Name $sn -StartupType Disabled -ErrorAction Stop
                    Stop-Service -Name $sn -Force -ErrorAction SilentlyContinue
                    $done += $sn
                }
            }
            return "[OK] Отключены службы: $($done -join ', ')"
        }
        'P4' {
            Set-MpPreference -ScanAvgCPULoadFactor 20 -ErrorAction Stop
            return '[OK] Defender ScanAvgCPULoadFactor = 20 (защита полностью активна).'
        }
        'P5' {
            $pKey = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Themes\Personalize'
            if (-not (Test-Path -LiteralPath $pKey)) { New-Item -Path $pKey -Force | Out-Null }
            Set-ItemProperty -LiteralPath $pKey -Name 'EnableTransparency' -Type DWord -Value 0 -ErrorAction Stop
            Set-ItemProperty -LiteralPath 'HKCU:\Control Panel\Desktop' -Name 'MenuShowDelay' -Type String -Value '100' -ErrorAction Stop
            return '[OK] Прозрачность отключена, MenuShowDelay = 100 мс (перезайдите/перезагрузите для полного эффекта).'
        }
        'P6' {
            $gPol = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR'
            if (-not (Test-Path -LiteralPath $gPol)) { New-Item -Path $gPol -Force | Out-Null }
            Set-ItemProperty -LiteralPath $gPol -Name 'AllowGameDVR' -Type DWord -Value 0 -ErrorAction Stop
            $gUser = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\GameDVR'
            if (-not (Test-Path -LiteralPath $gUser)) { New-Item -Path $gUser -Force | Out-Null }
            Set-ItemProperty -LiteralPath $gUser -Name 'AppCaptureEnabled' -Type DWord -Value 0 -ErrorAction Stop
            $gCfg = 'HKCU:\System\GameConfigStore'
            if (-not (Test-Path -LiteralPath $gCfg)) { New-Item -Path $gCfg -Force | Out-Null }
            Set-ItemProperty -LiteralPath $gCfg -Name 'GameDVR_Enabled' -Type DWord -Value 0 -ErrorAction Stop
            return '[OK] Фоновая запись Game DVR отключена.'
        }
        'P7' {
            $ngens = @(Get-ChildItem "$env:windir\Microsoft.NET\Framework64" -Recurse -Filter 'ngen.exe' -ErrorAction SilentlyContinue | Sort-Object FullName -Descending | Select-Object -First 1)
            if ($ngens.Count -eq 0) { return '[ПРОПУСК] ngen.exe не найден.' }
            Write-Host '    Выполняю ngen executeQueuedItems (1–5 мин)...' -ForegroundColor DarkGray
            & $ngens[0].FullName executeQueuedItems | Out-Null
            return '[OK] Очередь оптимизации .NET (mscorsvw) завершена.'
        }
        'G1' {
            $gKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers'
            $cur = $null
            if (Test-Path -LiteralPath $gKey) {
                $k = Get-Item -LiteralPath $gKey -ErrorAction SilentlyContinue
                if ($k -and ($k.GetValueNames() -contains 'HwSchMode')) { $cur = $k.GetValue('HwSchMode') }
            }
            $curText = switch ($cur) { 2 { 'ВКЛ (2)' } 1 { 'ВЫКЛ (1)' } default { 'по умолчанию' } }
            Write-Host "    Сейчас HAGS (HwSchMode) = $curText." -ForegroundColor Cyan
            $ans = Read-Host '    [1] Включить (2)  [2] Выключить (1)  [0] Пропустить'
            if ($ans -eq '1') {
                if (-not (Test-Path -LiteralPath $gKey)) { New-Item -Path $gKey -Force | Out-Null }
                Set-ItemProperty -LiteralPath $gKey -Name 'HwSchMode' -Type DWord -Value 2 -ErrorAction Stop
                return '[OK] HAGS включено (HwSchMode=2, нужна перезагрузка).'
            } elseif ($ans -eq '2') {
                if (-not (Test-Path -LiteralPath $gKey)) { New-Item -Path $gKey -Force | Out-Null }
                Set-ItemProperty -LiteralPath $gKey -Name 'HwSchMode' -Type DWord -Value 1 -ErrorAction Stop
                return '[OK] HAGS выключено (HwSchMode=1, нужна перезагрузка).'
            }
            return '[ОТМЕНЕНО] HAGS без изменений.'
        }
        'S1' {
            Write-Host '    Запуск DISM /CheckHealth...' -ForegroundColor DarkGray
            & dism.exe /Online /Cleanup-Image /CheckHealth
            return "[OK] Проверка DISM /CheckHealth завершена (код $LASTEXITCODE)."
        }
        'S2' {
            $ans = Read-Host '    DISM /RestoreHealth + sfc /scannow могут занять 10–35 минут. Начать? [y/N]'
            if ($ans -notin @('y', 'Y', 'д', 'Д', 'yes')) { return '[ОТМЕНЕНО] Ремонт системы пропущен.' }
            Write-Host '    [1/2] DISM /Online /Cleanup-Image /RestoreHealth...' -ForegroundColor Yellow
            & dism.exe /Online /Cleanup-Image /RestoreHealth
            $dismCode = $LASTEXITCODE
            Write-Host '    [2/2] sfc /scannow...' -ForegroundColor Yellow
            & sfc.exe /scannow
            $sfcCode = $LASTEXITCODE
            return "[OK] DISM (код $dismCode) и SFC (код $sfcCode) завершены."
        }
        default {
            return "[ОШИБКА] Неизвестный пункт: $Id"
        }
    }
}
