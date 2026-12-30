# WinPulse - Safe & Reversible Optimizations Catalog (v1.2)
# Every change is backed up in JSON snapshot before execution (see Snapshot.ps1).

Set-StrictMode -Version Latest

function Get-WinPulseTweaks {
    return @(
        # --- DISK / SSD / HDD ---
        [pscustomobject]@{ Id = 'D1';  Category = 'Диск / SSD / HDD'; Risk = 'БЕЗОПАСНО'; Reboot = $false; Name = 'ReTrim на всех SSD'; Desc = 'Отправляет команду TRIM (Optimize-Volume -ReTrim) на все SSD-тома.' }
        [pscustomobject]@{ Id = 'D2';  Category = 'Диск / SSD / HDD'; Risk = 'БЕЗОПАСНО'; Reboot = $false; Name = 'Отключить LastAccess (DisableLastAccess=1)'; Desc = 'Убирает лишнюю перезапись времени доступа при каждом чтении файла.' }
        [pscustomobject]@{ Id = 'D3';  Category = 'Диск / SSD / HDD'; Risk = 'БЕЗОПАСНО'; Reboot = $true;  Name = 'Отключить SysMain (Superfetch)'; Desc = 'Снижает скачки фонового I/O на системном SSD (особенно DRAM-less).' }
        [pscustomobject]@{ Id = 'D4';  Category = 'Диск / SSD / HDD'; Risk = 'БЕЗОПАСНО'; Reboot = $false; Name = 'Запретить засыпание HDD (от сети)'; Desc = 'Таймаут отключения дисков AC=0 — HDD не паркуется и не фризит при пробуждении.' }
        [pscustomobject]@{ Id = 'D5';  Category = 'Диск / SSD / HDD'; Risk = 'БЕЗОПАСНО'; Reboot = $true;  Name = 'Отключить «Быстрый запуск» (Fast Startup)'; Desc = 'HiberbootEnabled=0 — чистая загрузка Windows без залипших драйверов.' }
        [pscustomobject]@{ Id = 'D6';  Category = 'Диск / SSD / HDD'; Risk = 'СРЕДНЕ';    Reboot = $false; Name = 'Отключить гибернацию (powercfg /h off)'; Desc = 'Удаляет hiberfil.sys и освобождает место на C: (не включайте, если нужна гибернация!).' }
        [pscustomobject]@{ Id = 'D7';  Category = 'Диск / SSD / HDD'; Risk = 'БЕЗОПАСНО'; Reboot = $false; Name = 'Анализ и дефрагментация только HDD'; Desc = 'Дефрагментирует HDD лишь если фрагментация >10% (SSD никогда не трогает).' }
        [pscustomobject]@{ Id = 'D8';  Category = 'Диск / SSD / HDD'; Risk = 'БЕЗОПАСНО'; Reboot = $false; Name = 'Очистка временных файлов и кэша обновлений'; Desc = 'Чистит %TEMP%, C:\Windows\Temp и SoftwareDistribution\Download.' }
        [pscustomobject]@{ Id = 'D9';  Category = 'Диск / SSD / HDD'; Risk = 'БЕЗОПАСНО'; Reboot = $true;  Name = 'Отключить короткие имена NTFS 8.3'; Desc = 'fsutil disable8dot3=1 — меньше лишней работы NTFS при создании файлов на SSD.' }
        [pscustomobject]@{ Id = 'D10'; Category = 'Диск / SSD / HDD'; Risk = 'БЕЗОПАСНО'; Reboot = $false; Name = 'Очистка старых отчётов о сбоях и минидампов'; Desc = 'Удаляет старые отчёты WER и C:\Windows\Minidump (личные файлы не трогает).' }

        # --- RAM / STARTUP ---
        [pscustomobject]@{ Id = 'R1'; Category = 'ОЗУ и автозагрузка'; Risk = 'СРЕДНЕ';    Reboot = $true;  Name = 'Переключить Memory Compression'; Desc = 'На 8–16 ГБ лучше ВКЛ; на 32+ ГБ можно выключить ради CPU.' }
        [pscustomobject]@{ Id = 'R2'; Category = 'ОЗУ и автозагрузка'; Risk = 'СРЕДНЕ';    Reboot = $true;  Name = 'Настройка файла подкачки (Pagefile)'; Desc = 'Автоуправление Windows или фиксированный размер без рывков ресайза.' }
        [pscustomobject]@{ Id = 'R3'; Category = 'ОЗУ и автозагрузка'; Risk = 'БЕЗОПАСНО'; Reboot = $false; Name = 'Разовая мягкая разгрузка ОЗУ (EmptyWorkingSet)'; Desc = 'Освобождает рабочие наборы фоновых процессов прямо сейчас.' }
        [pscustomobject]@{ Id = 'R4'; Category = 'ОЗУ и автозагрузка'; Risk = 'БЕЗОПАСНО'; Reboot = $true;  Name = 'Отключить автозапуск/фоновый режим Edge'; Desc = 'StartupBoost=0, BackgroundMode=0, удаление MicrosoftEdgeAutoLaunch.' }
        [pscustomobject]@{ Id = 'R5'; Category = 'ОЗУ и автозагрузка'; Risk = 'БЕЗОПАСНО'; Reboot = $false; Name = 'Менеджер автозагрузки (выборочно)'; Desc = 'Выключает выбранные Run-записи с полным сохранением в снимок для отката.' }
        [pscustomobject]@{ Id = 'R6'; Category = 'ОЗУ и автозагрузка'; Risk = 'БЕЗОПАСНО'; Reboot = $false; Name = 'Запустить фоновый MemGuard (авто-очистка ОЗУ)'; Desc = 'Аналог Mem Reduct: следит за ОЗУ в фоне и чистит только при превышении порога (по умолч. 80%).' }

        # --- CPU / POWER / RESPONSIVENESS ---
        [pscustomobject]@{ Id = 'P1';  Category = 'CPU, питание и отклик'; Risk = 'БЕЗОПАСНО'; Reboot = $false; Name = 'Схема питания «Высокая производительность»'; Desc = 'Активирует High Performance (старый GUID в снимке).' }
        [pscustomobject]@{ Id = 'P2';  Category = 'CPU, питание и отклик'; Risk = 'БЕЗОПАСНО'; Reboot = $false; Name = 'Отключить PCIe ASPM (энергосбережение шины)'; Desc = 'Убирает микрофризы контроллеров и NVMe.' }
        [pscustomobject]@{ Id = 'P3';  Category = 'CPU, питание и отклик'; Risk = 'БЕЗОПАСНО'; Reboot = $false; Name = 'Отключить телеметрию DiagTrack и WerSvc'; Desc = 'Меньше фоновой активности диска и сети.' }
        [pscustomobject]@{ Id = 'P4';  Category = 'CPU, питание и отклик'; Risk = 'БЕЗОПАСНО'; Reboot = $false; Name = 'Лимит фонового скана Defender (CPU=20%)'; Desc = 'Защита остаётся 100% включённой, но сканы меньше тормозят ПК.' }
        [pscustomobject]@{ Id = 'P5';  Category = 'CPU, питание и отклик'; Risk = 'БЕЗОПАСНО'; Reboot = $true;  Name = 'Отклик интерфейса (прозрачность + меню)'; Desc = 'Выключает прозрачность и ставит MenuShowDelay=100 мс.' }
        [pscustomobject]@{ Id = 'P6';  Category = 'CPU, питание и отклик'; Risk = 'БЕЗОПАСНО'; Reboot = $true;  Name = 'Отключить фоновую запись Game DVR'; Desc = 'AppCaptureEnabled=0 и AllowGameDVR=0 для ровного FPS.' }
        [pscustomobject]@{ Id = 'P7';  Category = 'CPU, питание и отклик'; Risk = 'БЕЗОПАСНО'; Reboot = $false; Name = 'Завершить очередь .NET (ngen)'; Desc = 'Докомпилирует сборки, чтобы mscorsvw.exe не тормозил запуск Windows.' }
        [pscustomobject]@{ Id = 'P8';  Category = 'CPU, питание и отклик'; Risk = 'БЕЗОПАСНО'; Reboot = $true;  Name = 'Приоритет CPU активному окну (0x26)'; Desc = 'Win32PrioritySeparation=0x26 — более отзывчивые игры и активные программы.' }
        [pscustomobject]@{ Id = 'P9';  Category = 'CPU, питание и отклик'; Risk = 'СРЕДНЕ';    Reboot = $true;  Name = 'Отключить CPU Power Throttling'; Desc = 'PowerThrottlingOff=1 — стабильные частоты (на ноутбуке снижает автономность).' }
        [pscustomobject]@{ Id = 'P10'; Category = 'CPU, питание и отклик'; Risk = 'БЕЗОПАСНО'; Reboot = $true;  Name = 'Отключить фоновую работу UWP-приложений'; Desc = 'GlobalUserDisabled=1 — Store-приложения не висят зря в ОЗУ и CPU.' }

        # --- GPU ---
        [pscustomobject]@{ Id = 'G1'; Category = 'Видеокарта (GPU)'; Risk = 'СРЕДНЕ';    Reboot = $true;  Name = 'Аппаратное планирование GPU (HAGS)'; Desc = 'Переключает HwSchMode (2=ВКЛ / 1=ВЫКЛ).' }
        [pscustomobject]@{ Id = 'G2'; Category = 'Видеокарта (GPU)'; Risk = 'БЕЗОПАСНО'; Reboot = $false; Name = 'Отключить оверлей Xbox Game Bar'; Desc = 'UseNexusForGameBarEnabled=0, ShowStartupPanel=0.' }
        [pscustomobject]@{ Id = 'G3'; Category = 'Видеокарта (GPU)'; Risk = 'БЕЗОПАСНО'; Reboot = $false; Name = 'Очистить кэш шейдеров (DirectX/NVIDIA/AMD)'; Desc = 'Удаляет старый кэш D3DSCache/DXCache (восстанавливается автоматически).' }

        # --- NETWORK ---
        [pscustomobject]@{ Id = 'N1'; Category = 'Сеть и пинг'; Risk = 'БЕЗОПАСНО'; Reboot = $false; Name = 'Сброс DNS-кэша и быстрый DNS (1.1.1.1 / 8.8.8.8 / DHCP)'; Desc = 'Очищает кэш резолвера и даёт выбрать DNS (прежний сохраняется в снимок).' }
        [pscustomobject]@{ Id = 'N2'; Category = 'Сеть и пинг'; Risk = 'БЕЗОПАСНО'; Reboot = $true;  Name = 'Снять лимит мультимедиа-сети (NetworkThrottlingIndex)'; Desc = 'Ставит 0xFFFFFFFF — снижает задержки сети во время игр и звонков.' }

        # --- REPAIR ---
        [pscustomobject]@{ Id = 'S1'; Category = 'Ремонт системы'; Risk = 'БЕЗОПАСНО'; Reboot = $false; Name = 'Быстрая проверка DISM (/CheckHealth)'; Desc = 'Только чтение (~2 сек): проверяет целостность WinSxS.' }
        [pscustomobject]@{ Id = 'S2'; Category = 'Ремонт системы'; Risk = 'СРЕДНЕ';    Reboot = $true;  Name = 'Восстановление DISM + SFC (живой вывод)'; Desc = 'DISM /RestoreHealth + sfc /scannow с процентами (10–35 мин).' }
    )
}

function Clear-DirectoryContentsSafe {
    param([string[]]$Paths)
    $before = [int64]0
    foreach ($p in $Paths) { $before += Get-FolderSizeBytes -Path $p }
    foreach ($p in $Paths) {
        if (Test-Path -LiteralPath $p) {
            Get-ChildItem -LiteralPath $p -Force -ErrorAction SilentlyContinue | ForEach-Object {
                Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
    $after = [int64]0
    foreach ($p in $Paths) { $after += Get-FolderSizeBytes -Path $p }
    return [pscustomobject]@{
        BeforeMB = [math]::Round($before / 1MB, 1)
        FreedMB  = [math]::Round([math]::Max(0, $before - $after) / 1MB, 1)
    }
}

function Invoke-WinPulseTweak {
    param(
        [string]$Id,
        $Diag,
        [string]$RootDir = ''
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
            return '[OK] DisableLastAccess = 1.'
        }
        'D3' {
            Set-Service -Name 'SysMain' -StartupType Disabled -ErrorAction Stop
            Stop-Service -Name 'SysMain' -Force -ErrorAction SilentlyContinue
            return '[OK] Служба SysMain остановлена и отключена.'
        }
        'D4' {
            powercfg /change disk-timeout-ac 0 | Out-Null
            return '[OK] Таймаут отключения дисков от сети = 0.'
        }
        'D5' {
            Set-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' -Name 'HiberbootEnabled' -Type DWord -Value 0 -ErrorAction Stop
            return '[OK] Быстрый запуск (HiberbootEnabled=0) отключён.'
        }
        'D6' {
            $ans = Read-Host '    Точно отключить гибернацию и удалить hiberfil.sys? [y/N]'
            if ($ans -notin @('y', 'Y', 'д', 'Д', 'yes')) { return '[ОТМЕНЕНО] Гибернация без изменений.' }
            powercfg /h off | Out-Null
            return '[OK] Гибернация отключена (powercfg /h off).'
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
                        Write-Host "    Фрагментация $pct% — дефрагментирую ${dl}:..." -ForegroundColor Yellow
                        Optimize-Volume -DriveLetter $dl -Defrag -ErrorAction Stop | Out-Null
                        $res += "${dl}: дефрагментирован (было $pct%)"
                    } else {
                        $res += "${dl}: норма ($pct%)"
                    }
                } else { $res += "${dl}: проанализирован" }
            }
            return "[OK] $($res -join ' | ')"
        }
        'D8' {
            $paths = @($env:TEMP, 'C:\Windows\Temp', 'C:\Windows\SoftwareDistribution\Download')
            $before = [int64]0
            foreach ($p in $paths) { $before += Get-FolderSizeBytes -Path $p }
            $mb = [math]::Round($before / 1MB, 1)
            $ans = Read-Host "    Очистить до $mb МБ (занятые файлы пропустятся)? [y/N]"
            if ($ans -notin @('y', 'Y', 'д', 'Д', 'yes')) { return '[ОТМЕНЕНО] Очистка пропущена.' }
            $wuWasRunning = $false
            $wuSvc = Get-Service -Name 'wuauserv' -ErrorAction SilentlyContinue
            if ($wuSvc -and $wuSvc.Status -eq 'Running') {
                $wuWasRunning = $true
                Stop-Service -Name 'wuauserv' -Force -ErrorAction SilentlyContinue
            }
            $r = Clear-DirectoryContentsSafe -Paths $paths
            if ($wuWasRunning) { Start-Service -Name 'wuauserv' -ErrorAction SilentlyContinue }
            return "[OK] Очищено примерно $($r.FreedMB) МБ."
        }
        'D9' {
            fsutil behavior set disable8dot3 1 | Out-Null
            return '[OK] Генерация коротких имён NTFS 8.3 отключена (disable8dot3=1).'
        }
        'D10' {
            $r = Clear-DirectoryContentsSafe -Paths @('C:\ProgramData\Microsoft\Windows\WER\ReportArchive', 'C:\Windows\Minidump')
            return "[OK] Очищено отчётов/минидампов: $($r.FreedMB) МБ (было $($r.BeforeMB) МБ)."
        }
        'R1' {
            $mm = Get-MMAgent -ErrorAction Stop
            Write-Host "    Сейчас Memory Compression = $($mm.MemoryCompression) (ОЗУ: $($Diag.TotalRamGB) ГБ)." -ForegroundColor Cyan
            $ans = Read-Host '    [1] Включить  [2] Выключить  [0] Пропустить'
            if ($ans -eq '1') { Enable-MMAgent -MemoryCompression -ErrorAction Stop | Out-Null; return '[OK] Memory Compression ВКЛЮЧЕНО.' }
            elseif ($ans -eq '2') { Disable-MMAgent -MemoryCompression -ErrorAction Stop | Out-Null; return '[OK] Memory Compression ВЫКЛЮЧЕНО.' }
            return '[ОТМЕНЕНО] Без изменений.'
        }
        'R2' {
            $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction Stop
            Write-Host "    AutomaticManagedPagefile = $($cs.AutomaticManagedPagefile)" -ForegroundColor Cyan
            $recMB = if ($Diag.TotalRamGB -le 8) { 8192 } elseif ($Diag.TotalRamGB -le 16) { 4096 } else { 2048 }
            Write-Host "    [1] Автоуправление  [2] Фикс. ${recMB} МБ на C:  [3] Свой размер  [0] Пропустить"
            $choice = Read-Host '    Выбор'
            if ($choice -eq '1') {
                Set-CimInstance -InputObject $cs -Property @{ AutomaticManagedPagefile = $true } -ErrorAction Stop | Out-Null
                return '[OK] Файл подкачки переведён на автоуправление.'
            } elseif ($choice -in @('2', '3')) {
                $sizeMB = $recMB
                if ($choice -eq '3') {
                    $raw = Read-Host '    Размер в МБ (1024–32768)'
                    if (-not [int]::TryParse($raw, [ref]$sizeMB) -or $sizeMB -lt 1024 -or $sizeMB -gt 32768) { return '[ОТМЕНЕНО] Некорректный размер.' }
                }
                Set-CimInstance -InputObject $cs -Property @{ AutomaticManagedPagefile = $false } -ErrorAction Stop | Out-Null
                $pfPath = "$env:SystemDrive\pagefile.sys"
                $esc = $pfPath.Replace('\', '\\')
                $ex = Get-CimInstance Win32_PageFileSetting -Filter "Name='$esc'" -ErrorAction SilentlyContinue
                if ($ex) { Set-CimInstance -InputObject $ex -Property @{ InitialSize = $sizeMB; MaximumSize = $sizeMB } -ErrorAction Stop | Out-Null }
                else { New-CimInstance -ClassName Win32_PageFileSetting -Property @{ Name = $pfPath; InitialSize = $sizeMB; MaximumSize = $sizeMB } -ErrorAction Stop | Out-Null }
                return "[OK] Файл подкачки зафиксирован: $sizeMB МБ."
            }
            return '[ОТМЕНЕНО] Без изменений.'
        }
        'R3' {
            $r = Invoke-MemGuardTrim
            return "[OK] Обработано процессов: $($r.TrimmedCount) | Освобождено (временно): $($r.FreedMB) МБ (сейчас свободно $($r.FreeAfterGB) ГБ)."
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
            return "[OK] Edge StartupBoost=0, BackgroundMode=0; удалено записей: $removed."
        }
        'R5' {
            $entries = @(Get-StartupRunEntries)
            if ($entries.Count -eq 0) { return '[ПРОПУСК] В ветках Run нет записей.' }
            for ($i = 0; $i -lt $entries.Count; $i++) {
                $e = $entries[$i]
                $hive = if ($e.Path -like 'HKCU:*') { 'HKCU' } else { 'HKLM' }
                Write-Host ("    [{0}] ({1}) {2} -> {3}" -f ($i + 1), $hive, $e.Name, $e.Value) -ForegroundColor Gray
            }
            $pick = Read-Host '    Номера для отключения через запятую (пусто = отмена)'
            if ([string]::IsNullOrWhiteSpace($pick)) { return '[ОТМЕНЕНО] Без изменений.' }
            $done = @()
            foreach ($tok in ($pick -split '[,\s]+' | Where-Object { $_ })) {
                $idx = 0
                if ([int]::TryParse($tok, [ref]$idx) -and $idx -ge 1 -and $idx -le $entries.Count) {
                    $target = $entries[$idx - 1]
                    if ($target.Name -match 'SecurityHealth|Windows Defender') { continue }
                    Remove-ItemProperty -LiteralPath $target.Path -Name $target.Name -ErrorAction Stop
                    $done += $target.Name
                }
            }
            if ($done.Count -eq 0) { return '[ОТМЕНЕНО] Ничего не отключено.' }
            return "[OK] Отключено (сохранено в снимок): $($done -join ', ')"
        }
        'R6' {
            return (Start-MemGuardBackground -RootDir $RootDir -ThresholdPct 80 -IntervalSec 60 -CooldownSec 120)
        }
        'P1' {
            powercfg /setactive 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c | Out-Null
            return '[OK] Схема «Высокая производительность» активирована.'
        }
        'P2' {
            powercfg /setacvalueindex SCHEME_CURRENT SUB_PCIEXPRESS ASPM 0 | Out-Null
            powercfg /setactive SCHEME_CURRENT | Out-Null
            return '[OK] PCIe ASPM = 0.'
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
            return '[OK] Defender ScanAvgCPULoadFactor = 20.'
        }
        'P5' {
            $pKey = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Themes\Personalize'
            if (-not (Test-Path -LiteralPath $pKey)) { New-Item -Path $pKey -Force | Out-Null }
            Set-ItemProperty -LiteralPath $pKey -Name 'EnableTransparency' -Type DWord -Value 0 -ErrorAction Stop
            Set-ItemProperty -LiteralPath 'HKCU:\Control Panel\Desktop' -Name 'MenuShowDelay' -Type String -Value '100' -ErrorAction Stop
            return '[OK] Прозрачность=0, MenuShowDelay=100 мс.'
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
            return '[OK] Game DVR отключён.'
        }
        'P7' {
            $ngens = @(Get-ChildItem "$env:windir\Microsoft.NET\Framework64" -Recurse -Filter 'ngen.exe' -ErrorAction SilentlyContinue | Sort-Object FullName -Descending | Select-Object -First 1)
            if ($ngens.Count -eq 0) { return '[ПРОПУСК] ngen.exe не найден.' }
            Write-Host '    Выполняю ngen executeQueuedItems (1–5 мин)...' -ForegroundColor DarkGray
            & $ngens[0].FullName executeQueuedItems | Out-Null
            return '[OK] Очередь .NET (mscorsvw) завершена.'
        }
        'P8' {
            Set-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' -Name 'Win32PrioritySeparation' -Type DWord -Value 0x26 -ErrorAction Stop
            return '[OK] Win32PrioritySeparation = 0x26 (приоритет активного окна/игры).'
        }
        'P9' {
            $ptKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling'
            if (-not (Test-Path -LiteralPath $ptKey)) { New-Item -Path $ptKey -Force | Out-Null }
            Set-ItemProperty -LiteralPath $ptKey -Name 'PowerThrottlingOff' -Type DWord -Value 1 -ErrorAction Stop
            return '[OK] CPU Power Throttling отключён (PowerThrottlingOff=1).'
        }
        'P10' {
            $bKey = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications'
            if (-not (Test-Path -LiteralPath $bKey)) { New-Item -Path $bKey -Force | Out-Null }
            Set-ItemProperty -LiteralPath $bKey -Name 'GlobalUserDisabled' -Type DWord -Value 1 -ErrorAction Stop
            return '[OK] Фоновая работа UWP-приложений отключена.'
        }
        'G1' {
            $gKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers'
            $cur = Get-RegValueOrNull -Path $gKey -Name 'HwSchMode'
            $curText = switch ($cur) { 2 { 'ВКЛ (2)' } 1 { 'ВЫКЛ (1)' } default { 'по умолчанию' } }
            Write-Host "    Сейчас HAGS = $curText." -ForegroundColor Cyan
            $ans = Read-Host '    [1] Включить (2)  [2] Выключить (1)  [0] Пропустить'
            if ($ans -eq '1') { Set-ItemProperty -LiteralPath $gKey -Name 'HwSchMode' -Type DWord -Value 2 -ErrorAction Stop; return '[OK] HAGS включено (нужна перезагрузка).' }
            elseif ($ans -eq '2') { Set-ItemProperty -LiteralPath $gKey -Name 'HwSchMode' -Type DWord -Value 1 -ErrorAction Stop; return '[OK] HAGS выключено (нужна перезагрузка).' }
            return '[ОТМЕНЕНО] Без изменений.'
        }
        'G2' {
            $gbKey = 'HKCU:\SOFTWARE\Microsoft\GameBar'
            if (-not (Test-Path -LiteralPath $gbKey)) { New-Item -Path $gbKey -Force | Out-Null }
            Set-ItemProperty -LiteralPath $gbKey -Name 'UseNexusForGameBarEnabled' -Type DWord -Value 0 -ErrorAction Stop
            Set-ItemProperty -LiteralPath $gbKey -Name 'ShowStartupPanel' -Type DWord -Value 0 -ErrorAction Stop
            return '[OK] Оверлей Xbox Game Bar отключён.'
        }
        'G3' {
            $paths = @(
                (Join-Path $env:LOCALAPPDATA 'D3DSCache'),
                (Join-Path $env:LOCALAPPDATA 'NVIDIA\DXCache'),
                (Join-Path $env:LOCALAPPDATA 'AMD\DxCache')
            )
            $r = Clear-DirectoryContentsSafe -Paths $paths
            return "[OK] Кэш шейдеров очищен: $($r.FreedMB) МБ (было $($r.BeforeMB) МБ)."
        }
        'N1' {
            ipconfig /flushdns | Out-Null
            $adapters = @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' -and $_.HardwareInterface })
            if ($adapters.Count -eq 0) { return '[OK] DNS-кэш сброшен (активные физические адаптеры не найдены).' }
            Write-Host "    DNS-кэш сброшен. Сменить DNS для ($($adapters.Name -join ', '))?" -ForegroundColor Cyan
            Write-Host '    [1] Cloudflare (1.1.1.1 / 1.0.0.1)  [2] Google (8.8.8.8 / 8.8.4.4)  [3] DHCP (авто)  [0] Оставить'
            $c = Read-Host '    Выбор'
            foreach ($ad in $adapters) {
                if ($c -eq '1') { Set-DnsClientServerAddress -InterfaceIndex $ad.ifIndex -ServerAddresses @('1.1.1.1', '1.0.0.1') -ErrorAction Stop }
                elseif ($c -eq '2') { Set-DnsClientServerAddress -InterfaceIndex $ad.ifIndex -ServerAddresses @('8.8.8.8', '8.8.4.4') -ErrorAction Stop }
                elseif ($c -eq '3') { Set-DnsClientServerAddress -InterfaceIndex $ad.ifIndex -ResetServerAddresses -ErrorAction Stop }
            }
            if ($c -in @('1', '2', '3')) { ipconfig /flushdns | Out-Null; return '[OK] DNS обновлён и кэш сброшен (старый DNS в снимке).' }
            return '[OK] DNS-кэш сброшен (серверы без изменений).'
        }
        'N2' {
            $nKey = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'
            if (-not (Test-Path -LiteralPath $nKey)) { New-Item -Path $nKey -Force | Out-Null }
            Set-ItemProperty -LiteralPath $nKey -Name 'NetworkThrottlingIndex' -Type DWord -Value (-1) -ErrorAction Stop
            return '[OK] NetworkThrottlingIndex = 0xFFFFFFFF (ограничение снято).'
        }
        'S1' {
            & dism.exe /Online /Cleanup-Image /CheckHealth
            return "[OK] DISM /CheckHealth завершён (код $LASTEXITCODE)."
        }
        'S2' {
            $ans = Read-Host '    DISM /RestoreHealth + sfc /scannow могут занять 10–35 мин. Начать? [y/N]'
            if ($ans -notin @('y', 'Y', 'д', 'Д', 'yes')) { return '[ОТМЕНЕНО] Ремонт пропущен.' }
            Write-Host '    [1/2] DISM /RestoreHealth...' -ForegroundColor Yellow
            & dism.exe /Online /Cleanup-Image /RestoreHealth
            $dismCode = $LASTEXITCODE
            Write-Host '    [2/2] sfc /scannow...' -ForegroundColor Yellow
            & sfc.exe /scannow
            $sfcCode = $LASTEXITCODE
            return "[OK] DISM (код $dismCode) и SFC (код $sfcCode) завершены."
        }
        default { return "[ОШИБКА] Неизвестный пункт: $Id" }
    }
}
