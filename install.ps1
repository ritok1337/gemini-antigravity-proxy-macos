# ==============================================================================
# Установщик точечного прокси для Google Gemini и Antigravity IDE на Windows 10/11
# Репозиторий: https://github.com/ritok1337/gemini-antigravity-proxy-macos
# Использует бесплатный ProxyBridge для Windows (WinDivert + авто-режим Вкл/Выкл)
# ==============================================================================
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
try { [Console]::OutputEncoding = [System.Text.Encoding]::UTF8 } catch {}

$RepoRawBase = 'https://raw.githubusercontent.com/ritok1337/gemini-antigravity-proxy-macos/main'
$FallbackInstallerUrl = 'https://github.com/InterceptSuite/ProxyBridge/releases/download/v4.4.0_Windows/ProxyBridge-Setup-4.4.0.exe'
$DataDir = 'C:\ProgramData\GoogleProxy'
$ProfilePath = Join-Path $DataDir 'google-proxy.pbprofile'
$ManagerPath = Join-Path $DataDir 'google-proxy.ps1'
$CmdWrapperPath = Join-Path $DataDir 'google-proxy.cmd'
$TaskName = 'GoogleProxyBridge'

# ------------------------------------------------------------------------------
# Автоматический запрос прав администратора (UAC)
# ------------------------------------------------------------------------------
$currentPrincipal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $currentPrincipal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Host 'Запрашиваю права администратора (нажмите «Да» в окне Windows)...' -ForegroundColor Cyan
    if ($PSCommandPath -and (Test-Path $PSCommandPath)) {
        Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`""
    } else {
        $tmpScript = Join-Path $env:TEMP 'google-proxy-install.ps1'
        Invoke-WebRequest -UseBasicParsing -Uri "$RepoRawBase/install.ps1" -OutFile $tmpScript
        Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$tmpScript`""
    }
    exit 0
}

function Write-Info($msg) { Write-Host "  [i] $msg" -ForegroundColor Cyan }
function Write-Ok($msg)   { Write-Host "  [OK] $msg" -ForegroundColor Green }
function Write-Warn($msg) { Write-Host "  [!] $msg" -ForegroundColor Yellow }
function Write-Err($msg)  { Write-Host "  [X] $msg" -ForegroundColor Red }
function Write-Step($msg) { Write-Host "`n==> $msg" -ForegroundColor White }

Clear-Host
Write-Host '==============================================================' -ForegroundColor Cyan
Write-Host '  Настройка прокси для Gemini и Antigravity на Windows 10/11  ' -ForegroundColor Cyan
Write-Host '  Точечно через ProxyBridge (бесплатно) • Кнопка Вкл/Выкл     ' -ForegroundColor Cyan
Write-Host '==============================================================' -ForegroundColor Cyan
Write-Host ''

# ------------------------------------------------------------------------------
# Шаг 1. Ввод и проверка прокси
# ------------------------------------------------------------------------------
Write-Step 'Шаг 1/5. Данные вашего прокси'
Write-Host 'Вставьте прокси в любом удобном формате:'
Write-Host '  • IP:ПОРТ:ЛОГИН:ПАРОЛЬ   (например: 185.10.20.30:1080:user:pass)'
Write-Host '  • socks5://ЛОГИН:ПАРОЛЬ@IP:ПОРТ'
Write-Host '  • http://ЛОГИН:ПАРОЛЬ@IP:ПОРТ'
Write-Host '  • IP:ПОРТ                (если без логина/пароля)'
Write-Host ''

function Parse-ProxyString([string]$raw) {
    $raw = $raw.Trim()
    if (-not $raw) { return $null }

    $type = ''
    $proxyHost = ''
    $port = ''
    $user = ''
    $pass = ''

    if ($raw -match '^(socks5h?|https?)://(.+)$') {
        $sc = $Matches[1].ToLower()
        $type = if ($sc.StartsWith('http')) { 'http' } else { 'socks5' }
        $rest = $Matches[2] -replace '/.*$', ''
        $atIdx = $rest.LastIndexOf('@')
        if ($atIdx -ge 0) {
            $auth = $rest.Substring(0, $atIdx)
            $hostPort = $rest.Substring($atIdx + 1)
            $cIdx = $auth.IndexOf(':')
            if ($cIdx -ge 0) {
                $user = $auth.Substring(0, $cIdx)
                $pass = $auth.Substring($cIdx + 1)
            } else {
                $user = $auth
            }
        } else {
            $hostPort = $rest
        }
        $hpIdx = $hostPort.LastIndexOf(':')
        if ($hpIdx -ge 0) {
            $proxyHost = $hostPort.Substring(0, $hpIdx)
            $port = $hostPort.Substring($hpIdx + 1)
        }
    } elseif ($raw.Contains('@')) {
        $atIdx = $raw.LastIndexOf('@')
        $auth = $raw.Substring(0, $atIdx)
        $hostPort = $raw.Substring($atIdx + 1)
        $cIdx = $auth.IndexOf(':')
        if ($cIdx -ge 0) {
            $user = $auth.Substring(0, $cIdx)
            $pass = $auth.Substring($cIdx + 1)
        } else {
            $user = $auth
        }
        $hpIdx = $hostPort.LastIndexOf(':')
        if ($hpIdx -ge 0) {
            $proxyHost = $hostPort.Substring(0, $hpIdx)
            $port = $hostPort.Substring($hpIdx + 1)
        }
    } else {
        $parts = $raw.Split(':')
        if ($parts.Length -eq 2) {
            $proxyHost = $parts[0]
            $port = $parts[1]
        } elseif ($parts.Length -ge 4) {
            $proxyHost = $parts[0]
            $port = $parts[1]
            $user = $parts[2]
            $pass = ($parts[3..($parts.Length - 1)] -join ':')
        }
    }

    $portInt = 0
    if (-not $proxyHost -or -not [int]::TryParse($port, [ref]$portInt) -or $portInt -lt 1 -or $portInt -gt 65535) {
        return $null
    }

    return [PSCustomObject]@{
        Type = $type
        Host = $proxyHost
        Port = [string]$portInt
        User = $user
        Pass = $pass
    }
}

function Test-ProxyConnectivity($cfg, [string]$proto) {
    $curlProto = if ($proto -eq 'socks5') { 'socks5h' } else { 'http' }
    $proxyUrl = "${curlProto}://$($cfg.Host):$($cfg.Port)"
    $argsList = @('-fsSL', '--max-time', '12', '-x', $proxyUrl)
    if ($cfg.User) {
        $argsList += @('--proxy-user', "$($cfg.User):$($cfg.Pass)")
    }
    $argsList += 'https://ipinfo.io/ip'

    try {
        $out = & curl.exe @argsList 2>$null
        if ($LASTEXITCODE -eq 0 -and $out) {
            return ($out | Out-String).Trim()
        }
    } catch {}
    return $null
}

function Check-IpReputation([string]$ip) {
    try {
        $resp = Invoke-RestMethod -Uri "http://proxycheck.io/v2/${ip}?vpn=3&asn=1&risk=1" -TimeoutSec 10
        $info = $resp.$ip
        if (-not $info) {
            Write-Warn 'Не удалось разобрать ответ proxycheck.io. Продолжаем.'
            return $true
        }
        $risk = if ($null -ne $info.risk) { [int]$info.risk } else { -1 }
        $ptype = if ($info.type) { $info.type } else { 'unknown' }
        $isProxy = if ($info.proxy) { $info.proxy } else { 'unknown' }
        $country = if ($info.country) { $info.country } else { '?' }
        $provider = if ($info.provider) { $info.provider } elseif ($info.organisation) { $info.organisation } else { '?' }
        $asn = if ($info.asn) { $info.asn } else { '?' }

        Write-Host "    Страна:    $country"
        Write-Host "    Провайдер: $provider ($asn)"
        Write-Host "    Тип:       $ptype | proxy/vpn: $isProxy | risk: $risk"

        if ($risk -ge 30 -or $isProxy -eq 'yes') {
            Write-Host ''
            Write-Warn "У этого IP высокий риск ($risk) или тип '$ptype' (хостинг/VPN)."
            Write-Warn 'Google почти наверняка заблокирует вход в Gemini (ошибка locationRejected)!'
            Write-Warn 'Для Gemini нужен чистый статический ISP / Residential прокси с risk ≈ 0.'
            $ans = Read-Host '  Всё равно продолжить с этим прокси? [y/N]'
            if ($ans -notmatch '^[yYдД]$') {
                return $false
            }
        } else {
            Write-Ok "IP чистый (risk: $risk) — отлично подходит для Gemini и Antigravity!"
        }
        return $true
    } catch {
        Write-Warn 'Сервис проверки репутации proxycheck.io временно недоступен. Продолжаем.'
        return $true
    }
}

$proxy = $null
while ($true) {
    $rawInput = Read-Host 'Прокси'
    $parsed = Parse-ProxyString $rawInput
    if (-not $parsed) {
        Write-Err 'Не удалось распознать строку. Пример: 185.10.20.30:1080:user:pass'
        continue
    }

    Write-Info "Проверяю подключение к $($parsed.Host):$($parsed.Port)..."
    $detectedIp = $null
    if ($parsed.Type) {
        $detectedIp = Test-ProxyConnectivity $parsed $parsed.Type
        if (-not $detectedIp) {
            Write-Err "Не удалось подключиться по $($parsed.Type). Проверьте IP, порт, логин и пароль."
            continue
        }
        Write-Ok "Прокси работает ($($parsed.Type.ToUpper()))! Внешний IP: $detectedIp"
    } else {
        $detectedIp = Test-ProxyConnectivity $parsed 'socks5'
        if ($detectedIp) {
            $parsed.Type = 'socks5'
            Write-Ok "Прокси работает (SOCKS5)! Внешний IP: $detectedIp"
        } else {
            $detectedIp = Test-ProxyConnectivity $parsed 'http'
            if ($detectedIp) {
                $parsed.Type = 'http'
                Write-Ok "Прокси работает (HTTP)! Внешний IP: $detectedIp"
            } else {
                Write-Err 'Не удалось подключиться ни по SOCKS5, ни по HTTP. Проверьте данные прокси.'
                continue
            }
        }
    }

    Write-Info "Проверяю «чистоту» IP $detectedIp для Google..."
    if (Check-IpReputation $detectedIp) {
        $proxy = $parsed
        break
    } else {
        Write-Host ''
        Write-Info 'Введите другой прокси:'
    }
}

# ------------------------------------------------------------------------------
# Шаг 2. Выбор режима работы
# ------------------------------------------------------------------------------
Write-Step 'Шаг 2/5. Как будем управлять прокси?'
Write-Host '  [1] Автоматический режим + кнопка «Вкл / Выкл» на Рабочем столе (Рекомендуется)'
Write-Host '      • Прокси работает сам в фоне и запускается вместе с Windows'
Write-Host '      • На Рабочем столе будет удобная кнопка для включения и выключения (перед VPN)'
Write-Host '  [2] Режим через окно программы ProxyBridge (GUI)'
Write-Host '      • Создаст готовый файл Google-Proxy.pbprofile на Рабочем столе для импорта в 1 клик'
Write-Host ''

$modeChoice = Read-Host 'Выберите вариант [1/2] (по умолчанию 1)'
if ($modeChoice -ne '2') {
    $modeChoice = '1'
    Write-Ok 'Выбран автоматический режим с кнопкой «Вкл / Выкл» на Рабочем столе.'
} else {
    Write-Ok 'Выбран режим через окно программы ProxyBridge (GUI).'
}

# ------------------------------------------------------------------------------
# Шаг 3. Установка ProxyBridge для Windows
# ------------------------------------------------------------------------------
Write-Step 'Шаг 3/5. Установка ProxyBridge для Windows'

$pbDir = 'C:\Program Files\ProxyBridge'
$pbCli = Join-Path $pbDir 'ProxyBridge_CLI.exe'
$pbGui = Join-Path $pbDir 'ProxyBridge.exe'

if (Test-Path $pbCli) {
    Write-Ok "ProxyBridge уже установлен в $pbDir"
} else {
    Write-Info 'Ищу последнюю версию ProxyBridge для Windows на GitHub...'
    $downloadUrl = $FallbackInstallerUrl
    try {
        $releases = Invoke-RestMethod -Uri 'https://api.github.com/repos/InterceptSuite/ProxyBridge/releases?per_page=25' -Headers @{ 'User-Agent' = 'GoogleProxyInstaller' } -TimeoutSec 15
        foreach ($rel in $releases) {
            foreach ($asset in $rel.assets) {
                if ($asset.name -match 'ProxyBridge-Setup.*\.exe$') {
                    $downloadUrl = $asset.browser_download_url
                    break
                }
            }
            if ($downloadUrl -ne $FallbackInstallerUrl) { break }
        }
    } catch {
        Write-Warn 'Не удалось получить список релизов с GitHub API — использую проверенную версию v4.4.0.'
    }

    $tmpExe = Join-Path $env:TEMP 'ProxyBridge-Setup.exe'
    Write-Info "Скачиваю ProxyBridge ($downloadUrl)..."
    Invoke-WebRequest -UseBasicParsing -Uri $downloadUrl -OutFile $tmpExe

    Write-Info 'Устанавливаю ProxyBridge (тихая установка)...'
    $proc = Start-Process -FilePath $tmpExe -ArgumentList '/S' -Wait -PassThru
    Remove-Item -Path $tmpExe -Force -ErrorAction SilentlyContinue

    if (-not (Test-Path $pbCli)) {
        Write-Err "Не удалось найти $pbCli после установки (код выхода: $($proc.ExitCode))."
        Write-Err 'Попробуйте скачать и установить ProxyBridge вручную: https://github.com/InterceptSuite/ProxyBridge/releases'
        Read-Host 'Нажмите Enter для выхода'
        exit 1
    }
    Write-Ok "ProxyBridge успешно установлен в $pbDir!"
}

# ------------------------------------------------------------------------------
# Шаг 4. Генерация Windows .pbprofile (с авто-поиском установленных exe)
# ------------------------------------------------------------------------------
Write-Step 'Шаг 4/5. Создание профиля и правил маршрутизации'

if (-not (Test-Path $DataDir)) {
    New-Item -ItemType Directory -Path $DataDir -Force | Out-Null
}

# Автоматически подхватываем реальные имена exe, если Gemini/Antigravity уже установлены
$agNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
foreach ($n in @('Antigravity.exe', 'language_server.exe', 'language_server_windows_x64.exe')) { [void]$agNames.Add($n) }
$agSearchRoots = @(
    (Join-Path $env:LOCALAPPDATA 'Programs\Antigravity'),
    'C:\Program Files\Antigravity'
)
foreach ($root in $agSearchRoots) {
    if (Test-Path $root) {
        Get-ChildItem -Path $root -Filter '*.exe' -Recurse -ErrorAction SilentlyContinue | ForEach-Object {
            if ($_.Name -match 'antigravity|language_server') { [void]$agNames.Add($_.Name) }
        }
    }
}

$gemNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
foreach ($n in @('Gemini.exe', 'GeminiApp.exe', 'GeminiAppLauncher.exe', 'agy.exe')) { [void]$gemNames.Add($n) }
$gemSearchRoots = @(
    (Join-Path $env:LOCALAPPDATA 'Gemini'),
    (Join-Path $env:LOCALAPPDATA 'Programs\Gemini'),
    'C:\Program Files\Gemini'
)
foreach ($root in $gemSearchRoots) {
    if (Test-Path $root) {
        Get-ChildItem -Path $root -Filter '*.exe' -Recurse -ErrorAction SilentlyContinue | ForEach-Object {
            if ($_.Name -match 'gemini|agy') { [void]$gemNames.Add($_.Name) }
        }
    }
}

$agProcList = ($agNames -join ';')
$gemProcList = ($gemNames -join ';')
$googleDomains = 'google.com;*.google.com;googleapis.com;*.googleapis.com;gstatic.com;*.gstatic.com;googleusercontent.com;*.googleusercontent.com;*.google'

# Точный формат Windows .pbprofile (Port — СТРОКА, SendDomainToProxy — true, чтобы DNS шёл через прокси)
$profileObj = [ordered]@{
    Version                 = '1.0'
    DefaultProxyConfigId    = 1
    IsTrafficLoggingEnabled = $false
    ProxyConfigs            = @(
        [ordered]@{
            Id                = 1
            Type              = $proxy.Type
            Host              = $proxy.Host
            Port              = [string]$proxy.Port
            Username          = $proxy.User
            Password          = $proxy.Pass
            SendDomainToProxy = $true
        }
    )
    ProxyRules              = @(
        [ordered]@{
            ProcessName       = $agProcList
            TargetHosts       = '*'
            TargetPorts       = '*'
            TargetDomains     = '*'
            Protocol          = 'TCP'
            Action            = 'PROXY'
            IsEnabled         = $true
            LocalhostViaProxy = $false
            ProxyConfigId     = 1
        },
        [ordered]@{
            ProcessName       = $agProcList
            TargetHosts       = '*'
            TargetPorts       = '*'
            TargetDomains     = '*'
            Protocol          = 'UDP'
            Action            = 'BLOCK'
            IsEnabled         = $true
            LocalhostViaProxy = $false
            ProxyConfigId     = 0
        },
        [ordered]@{
            ProcessName       = $gemProcList
            TargetHosts       = '*'
            TargetPorts       = '*'
            TargetDomains     = '*'
            Protocol          = 'TCP'
            Action            = 'PROXY'
            IsEnabled         = $true
            LocalhostViaProxy = $false
            ProxyConfigId     = 1
        },
        [ordered]@{
            ProcessName       = $gemProcList
            TargetHosts       = '*'
            TargetPorts       = '*'
            TargetDomains     = '*'
            Protocol          = 'UDP'
            Action            = 'BLOCK'
            IsEnabled         = $true
            LocalhostViaProxy = $false
            ProxyConfigId     = 0
        },
        [ordered]@{
            ProcessName       = 'msedgewebview2.exe'
            TargetHosts       = '*'
            TargetPorts       = '80;443'
            TargetDomains     = $googleDomains
            Protocol          = 'TCP'
            Action            = 'PROXY'
            IsEnabled         = $true
            LocalhostViaProxy = $false
            ProxyConfigId     = 1
        },
        [ordered]@{
            ProcessName       = 'msedgewebview2.exe'
            TargetHosts       = '*'
            TargetPorts       = '443'
            TargetDomains     = $googleDomains
            Protocol          = 'UDP'
            Action            = 'BLOCK'
            IsEnabled         = $true
            LocalhostViaProxy = $false
            ProxyConfigId     = 0
        }
    )
}

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$utf8Bom   = New-Object System.Text.UTF8Encoding($true)
$profileJson = $profileObj | ConvertTo-Json -Depth 6
[System.IO.File]::WriteAllText($ProfilePath, $profileJson, $utf8NoBom)

# Ограничиваем доступ к файлу профиля (SYSTEM + Администраторы)
try {
    & icacls.exe $ProfilePath /inheritance:r /grant:r 'SYSTEM:(F)' 'Administrators:(F)' | Out-Null
} catch {}

Write-Ok "Профиль сохранён в $ProfilePath"

# ------------------------------------------------------------------------------
# Создаём скрипт управления C:\ProgramData\GoogleProxy\google-proxy.ps1
# ------------------------------------------------------------------------------
$managerCode = @'
param(
    [Parameter(Position = 0)]
    [string]$Action = 'gui'
)

$ErrorActionPreference = 'SilentlyContinue'
$DataDir     = 'C:\ProgramData\GoogleProxy'
$ProfilePath = Join-Path $DataDir 'google-proxy.pbprofile'
$TaskName    = 'GoogleProxyBridge'
$PbDir       = 'C:\Program Files\ProxyBridge'
$PbCli       = Join-Path $PbDir 'ProxyBridge_CLI.exe'
$DesktopPath = [Environment]::GetFolderPath('Desktop')
$ShortcutPath = Join-Path $DesktopPath 'Google Proxy (Вкл-Выкл).lnk'

function Ensure-Admin {
    $p = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    if (-not $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" $Action"
        exit 0
    }
}

function Is-ProxyRunning {
    $proc = Get-Process -Name 'ProxyBridge_CLI' -ErrorAction SilentlyContinue
    return ($null -ne $proc)
}

function Register-ProxyTask {
    $act = New-ScheduledTaskAction -Execute $PbCli -Argument "--profile `"$ProfilePath`" --verbose 0" -WorkingDirectory $PbDir
    $trig = New-ScheduledTaskTrigger -AtStartup
    $princ = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
    $sett = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -RestartCount 3 -RestartInterval (New-TimeSpan -Minutes 1) -MultipleInstances IgnoreNew
    Register-ScheduledTask -TaskName $TaskName -Action $act -Trigger $trig -Principal $princ -Settings $sett -Force | Out-Null
}

function Start-GoogleProxy {
    Ensure-Admin
    # Закрываем GUI-версию ProxyBridge, если открыта, чтобы не было конфликта
    Get-Process -Name 'ProxyBridge' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    if (-not (Get-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue)) {
        Register-ProxyTask
    }
    Enable-ScheduledTask -TaskName $TaskName | Out-Null
    Start-ScheduledTask -TaskName $TaskName
    Start-Sleep -Seconds 2
}

function Stop-GoogleProxy {
    Ensure-Admin
    Stop-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue
    Disable-ScheduledTask -TaskName $TaskName -ErrorAction SilentlyContinue | Out-Null
    Get-Process -Name 'ProxyBridge_CLI' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 1
}

function Restart-GoogleApps {
    $apps = @('Gemini', 'GeminiApp', 'Antigravity')
    $toRelaunch = @()
    foreach ($name in $apps) {
        $procs = Get-Process -Name $name -ErrorAction SilentlyContinue
        if ($procs) {
            foreach ($pr in $procs) {
                if ($pr.Path -and ($toRelaunch -notcontains $pr.Path)) {
                    $toRelaunch += $pr.Path
                }
            }
            $procs | Stop-Process -Force -ErrorAction SilentlyContinue
        }
    }
    Get-Process -Name 'language_server*' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 1
    foreach ($exe in $toRelaunch) {
        Start-Process -FilePath $exe -ErrorAction SilentlyContinue
    }
    return $toRelaunch.Count
}

function Get-ProxyStatusText {
    $lines = @()
    if (Is-ProxyRunning) {
        $lines += 'Статус прокси: ВКЛЮЧЕН (работает в фоне)'
    } elseif (Get-Process -Name 'ProxyBridge' -ErrorAction SilentlyContinue) {
        $lines += 'Статус прокси: запущено окно ProxyBridge GUI'
    } else {
        $lines += 'Статус прокси: ВЫКЛЮЧЕН'
    }

    if (Test-Path $ProfilePath) {
        try {
            $prof = Get-Content -Path $ProfilePath -Raw -Encoding UTF8 | ConvertFrom-Json
            $c = $prof.ProxyConfigs[0]
            $cp = if ($c.Type -eq 'socks5') { 'socks5h' } else { 'http' }
            $argsList = @('-fsSL', '--max-time', '8', '-x', "${cp}://$($c.Host):$($c.Port)")
            if ($c.Username) { $argsList += @('--proxy-user', "$($c.Username):$($c.Password)") }
            $argsList += 'https://ipinfo.io/ip'
            $ip = (& curl.exe @argsList 2>$null | Out-String).Trim()
            if ($LASTEXITCODE -eq 0 -and $ip) {
                $lines += "Сервер прокси: OK (IP: $ip)"
            } else {
                $lines += 'Сервер прокси: ОШИБКА (не отвечает)'
            }
        } catch {
            $lines += 'Сервер прокси: не удалось проверить'
        }
    }
    return ($lines -join "`r`n")
}

function Uninstall-GoogleProxy {
    Ensure-Admin
    Stop-GoogleProxy
    Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue
    Remove-Item -Path $ShortcutPath -Force -ErrorAction SilentlyContinue
    Remove-Item -Path (Join-Path $DesktopPath 'Google-Proxy.pbprofile') -Force -ErrorAction SilentlyContinue
    # Планируем удаление папки после выхода скрипта
    Start-Process cmd.exe -WindowStyle Hidden -ArgumentList "/c timeout /t 2 /nobreak >nul & rmdir /s /q `"$DataDir`""
}

function Show-GuiDialog {
    Ensure-Admin
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    [System.Windows.Forms.Application]::EnableVisualStyles()

    $form = New-Object System.Windows.Forms.Form
    $form.Text = 'Google Proxy (Gemini и Antigravity)'
    $form.Size = New-Object System.Drawing.Size(430, 265)
    $form.StartPosition = 'CenterScreen'
    $form.FormBorderStyle = 'FixedDialog'
    $form.MaximizeBox = $false
    $form.MinimizeBox = $false
    $form.Font = New-Object System.Drawing.Font('Segoe UI', 10)

    $lblStatus = New-Object System.Windows.Forms.Label
    $lblStatus.Location = New-Object System.Drawing.Point(20, 20)
    $lblStatus.Size = New-Object System.Drawing.Size(375, 32)
    $lblStatus.Font = New-Object System.Drawing.Font('Segoe UI', 12, [System.Drawing.FontStyle]::Bold)

    $lblHint = New-Object System.Windows.Forms.Label
    $lblHint.Location = New-Object System.Drawing.Point(20, 58)
    $lblHint.Size = New-Object System.Drawing.Size(375, 50)

    $btnToggle = New-Object System.Windows.Forms.Button
    $btnToggle.Location = New-Object System.Drawing.Point(20, 120)
    $btnToggle.Size = New-Object System.Drawing.Size(375, 42)
    $btnToggle.Font = New-Object System.Drawing.Font('Segoe UI', 10.5, [System.Drawing.FontStyle]::Bold)

    $btnCheck = New-Object System.Windows.Forms.Button
    $btnCheck.Text = 'Проверить'
    $btnCheck.Location = New-Object System.Drawing.Point(20, 175)
    $btnCheck.Size = New-Object System.Drawing.Size(120, 34)

    $btnRestart = New-Object System.Windows.Forms.Button
    $btnRestart.Text = 'Перезапустить приложения'
    $btnRestart.Location = New-Object System.Drawing.Point(148, 175)
    $btnRestart.Size = New-Object System.Drawing.Size(172, 34)

    $btnClose = New-Object System.Windows.Forms.Button
    $btnClose.Text = 'Закрыть'
    $btnClose.Location = New-Object System.Drawing.Point(326, 175)
    $btnClose.Size = New-Object System.Drawing.Size(69, 34)

    $refreshUi = {
        if (Is-ProxyRunning) {
            $lblStatus.Text = '● Прокси сейчас ВКЛЮЧЕН'
            $lblStatus.ForeColor = [System.Drawing.Color]::FromArgb(20, 130, 50)
            $lblHint.Text = "Gemini и Antigravity работают через прокси.`r`nПеред включением обычного VPN нажмите кнопку ниже."
            $btnToggle.Text = 'Выключить прокси (для VPN)'
        } else {
            $lblStatus.Text = '○ Прокси сейчас ВЫКЛЮЧЕН'
            $lblStatus.ForeColor = [System.Drawing.Color]::FromArgb(120, 120, 120)
            $lblHint.Text = "Сейчас можно пользоваться обычным VPN.`r`nКогда выключите VPN — включите прокси обратно."
            $btnToggle.Text = 'Включить прокси'
        }
    }

    $btnToggle.Add_Click({
        $btnToggle.Enabled = $false
        if (Is-ProxyRunning) {
            Stop-GoogleProxy
            & $refreshUi
            $ans = [System.Windows.Forms.MessageBox]::Show("Прокси выключен — можно включать VPN.`r`nПерезапустить Gemini и Antigravity?", 'Google Proxy', 'YesNo', 'Question')
            if ($ans -eq 'Yes') { Restart-GoogleApps | Out-Null }
        } else {
            Start-GoogleProxy
            & $refreshUi
            $ans = [System.Windows.Forms.MessageBox]::Show("Прокси включен!`r`nПерезапустить Gemini и Antigravity, чтобы они подключились через прокси?", 'Google Proxy', 'YesNo', 'Question')
            if ($ans -eq 'Yes') { Restart-GoogleApps | Out-Null }
        }
        $btnToggle.Enabled = $true
    })

    $btnCheck.Add_Click({
        $btnCheck.Enabled = $false
        $txt = Get-ProxyStatusText
        [System.Windows.Forms.MessageBox]::Show($txt, 'Статус Google Proxy', 'OK', 'Information') | Out-Null
        $btnCheck.Enabled = $true
    })

    $btnRestart.Add_Click({
        $cnt = Restart-GoogleApps
        if ($cnt -gt 0) {
            [System.Windows.Forms.MessageBox]::Show("Перезапущено приложений: $cnt", 'Google Proxy', 'OK', 'Information') | Out-Null
        } else {
            [System.Windows.Forms.MessageBox]::Show('Gemini и Antigravity сейчас не запущены.', 'Google Proxy', 'OK', 'Information') | Out-Null
        }
    })

    $btnClose.Add_Click({ $form.Close() })

    & $refreshUi
    $form.Controls.AddRange(@($lblStatus, $lblHint, $btnToggle, $btnCheck, $btnRestart, $btnClose))
    [void]$form.ShowDialog()
}

switch ($Action.ToLower()) {
    'on'           { Start-GoogleProxy; Write-Host 'Google Proxy: ВКЛЮЧЕН' }
    'off'          { Stop-GoogleProxy;  Write-Host 'Google Proxy: ВЫКЛЮЧЕН' }
    'toggle'       { if (Is-ProxyRunning) { Stop-GoogleProxy; Write-Host 'OFF' } else { Start-GoogleProxy; Write-Host 'ON' } }
    'status'       { Write-Host (Get-ProxyStatusText) }
    'restart-apps' { Restart-GoogleApps | Out-Null }
    'uninstall'    { Uninstall-GoogleProxy; Write-Host 'Google Proxy удалён.' }
    default        { Show-GuiDialog }
}
'@

[System.IO.File]::WriteAllText($ManagerPath, $managerCode, $utf8Bom)

# Консольная команда google-proxy
$cmdContent = "@echo off`r`npowershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$ManagerPath`" %*`r`n"
[System.IO.File]::WriteAllText($CmdWrapperPath, $cmdContent, $utf8NoBom)

# Добавляем C:\ProgramData\GoogleProxy в системный PATH (если ещё нет)
$sysPath = [Environment]::GetEnvironmentVariable('Path', 'Machine')
if ($sysPath -notlike "*$DataDir*") {
    [Environment]::SetEnvironmentVariable('Path', "$sysPath;$DataDir", 'Machine')
}
Write-Ok 'Установлена утилита управления google-proxy'

# ------------------------------------------------------------------------------
# Шаг 5. Запуск и ярлык на Рабочем столе
# ------------------------------------------------------------------------------
Write-Step 'Шаг 5/5. Финальная настройка и ярлык на Рабочем столе'

$desktopDir = [Environment]::GetFolderPath('Desktop')

if ($modeChoice -eq '1') {
    # Регистрируем фоновую задачу и сразу запускаем
    Write-Info 'Настраиваю автозапуск Google Proxy в фоне...'
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $ManagerPath on

    # Создаём ярлык «Google Proxy (Вкл-Выкл).lnk» на Рабочем столе с авто-флагом «От имени администратора»
    $shortcutPath = Join-Path $desktopDir 'Google Proxy (Вкл-Выкл).lnk'
    $wsh = New-Object -ComObject WScript.Shell
    $sc = $wsh.CreateShortcut($shortcutPath)
    $sc.TargetPath = 'powershell.exe'
    $sc.Arguments = "-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$ManagerPath`" gui"
    $sc.WorkingDirectory = $DataDir
    $sc.Description = 'Включить или выключить прокси для Gemini и Antigravity'
    if (Test-Path $pbGui) {
        $sc.IconLocation = "$pbGui,0"
    }
    $sc.Save()

    # Проставляем бит RunAsAdministrator в .lnk (байт 0x15, флаг 0x20)
    $bytes = [System.IO.File]::ReadAllBytes($shortcutPath)
    $bytes[0x15] = $bytes[0x15] -bor 0x20
    [System.IO.File]::WriteAllBytes($shortcutPath, $bytes)

    Write-Ok "На Рабочем столе создана кнопка: «Google Proxy (Вкл-Выкл)»"

    # Перезапускаем Gemini/Antigravity, если уже были открыты
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $ManagerPath restart-apps
} else {
    # GUI режим: кладём готовый профиль на Рабочий стол и открываем ProxyBridge
    $desktopProfile = Join-Path $desktopDir 'Google-Proxy.pbprofile'
    [System.IO.File]::WriteAllText($desktopProfile, $profileJson, $utf8NoBom)
    Write-Ok "Готовый файл профиля создан на Рабочем столе: Google-Proxy.pbprofile"
    if (Test-Path $pbGui) {
        Write-Info 'Открываю ProxyBridge...'
        Start-Process -FilePath $pbGui
    }
    Write-Host ''
    Write-Host 'Что осталось сделать в окне ProxyBridge (1 раз):'
    Write-Host '  1. Нажмите Import и выберите файл Google-Proxy.pbprofile с Рабочего стола.'
    Write-Host '  2. Перезапустите Gemini и Antigravity.'
}

# ------------------------------------------------------------------------------
# Итог
# ------------------------------------------------------------------------------
Write-Host ''
Write-Host '==============================================================' -ForegroundColor Green
Write-Host '  [OK] ГОТОВО! Настройка завершена.' -ForegroundColor Green
Write-Host '==============================================================' -ForegroundColor Green
Write-Host ''
if ($modeChoice -eq '1') {
    Write-Host 'Как пользоваться дальше:'
    Write-Host '  • Прокси уже работает в фоне и сам включится после перезагрузки ПК.'
    Write-Host '  • Если нужно включить обычный VPN:'
    Write-Host '      1. Дважды кликните «Google Proxy (Вкл-Выкл)» на Рабочем столе → «Выключить прокси (для VPN)».'
    Write-Host '      2. Пользуйтесь VPN. Когда выключите VPN — так же включите прокси обратно.'
    Write-Host '  • В PowerShell / CMD доступны команды: google-proxy status | on | off | uninstall'
} else {
    Write-Host 'Как пользоваться дальше:'
    Write-Host '  • Импортируйте Google-Proxy.pbprofile в ProxyBridge (файл лежит на Рабочем столе).'
    Write-Host '  • Когда включаете VPN — снимите галочку Proxy → Enable ProxyBridge.'
}
Write-Host ''
Write-Host 'Теперь откройте Gemini и Antigravity и пройдите вход в Google-аккаунт.'
Write-Host ''
Read-Host 'Нажмите Enter, чтобы закрыть окно'
