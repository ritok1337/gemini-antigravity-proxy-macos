#!/usr/bin/env bash
# ==============================================================================
# Установщик точечного прокси для Google Gemini и Antigravity IDE на macOS
# Репозиторий: https://github.com/ritok1337/gemini-antigravity-proxy-macos
# Работает на чистом macOS 13+ (Intel и Apple Silicon) без Homebrew и Xcode.
# ==============================================================================
set -euo pipefail

# Цвета для понятного вывода
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

CONFIG_DIR="$HOME/.google-proxy"
PROFILE_PATH="$CONFIG_DIR/google-proxy.pbprofile"
RUNNER_PATH="$CONFIG_DIR/run-proxybridge.sh"
LOG_FILE="$CONFIG_DIR/proxybridge.log"
ERR_FILE="$CONFIG_DIR/proxybridge.err.log"
PLIST_LABEL="com.google-proxy.bridge"
PLIST_PATH="$HOME/Library/LaunchAgents/${PLIST_LABEL}.plist"
MANAGER_BIN="/usr/local/bin/google-proxy"
DESKTOP_APP="$HOME/Desktop/Google Proxy (Вкл-Выкл).app"
FALLBACK_PKG_URL="https://github.com/InterceptSuite/ProxyBridge/releases/download/v4.3.0_Macos/ProxyBridge-v4.3.0-Universal-Installer.pkg"

info()    { printf "${BLUE}ℹ${NC}  %s\n" "$1"; }
ok()      { printf "${GREEN}✔${NC}  %s\n" "$1"; }
warn()    { printf "${YELLOW}⚠${NC}  %s\n" "$1"; }
err()     { printf "${RED}✖${NC}  %s\n" "$1"; }
step()    { printf "\n${BOLD}${CYAN}▶ %s${NC}\n" "$1"; }

# Безопасное чтение ввода даже при запуске через `curl ... | bash`
ask() {
    local prompt="$1"
    local varname="$2"
    local val=""
    printf "%b" "$prompt" > /dev/tty
    IFS= read -r val < /dev/tty || true
    printf -v "$varname" '%s' "$val"
}

ask_secret() {
    local prompt="$1"
    local varname="$2"
    local val=""
    printf "%b" "$prompt" > /dev/tty
    IFS= read -rs val < /dev/tty || true
    printf "\n" > /dev/tty
    printf -v "$varname" '%s' "$val"
}

# Проверка ОС
if [[ "$(uname -s)" != "Darwin" ]]; then
    err "Этот скрипт предназначен только для macOS."
    err "Для Windows используйте install.ps1."
    exit 1
fi

clear 2>/dev/null || true
printf "${BOLD}${CYAN}"
cat << 'BANNER'
╔══════════════════════════════════════════════════════════════╗
║   Настройка прокси для Gemini и Antigravity на macOS         ║
║   Точечно через ProxyBridge • Без VPN • Кнопка Вкл/Выкл      ║
╚══════════════════════════════════════════════════════════════╝
BANNER
printf "${NC}\n"

# ------------------------------------------------------------------------------
# Шаг 1. Ввод и проверка прокси
# ------------------------------------------------------------------------------
step "Шаг 1/5. Данные вашего прокси"
echo "Вставьте прокси в любом удобном формате:"
echo "  • IP:ПОРТ:ЛОГИН:ПАРОЛЬ   (например: 185.10.20.30:1080:user:pass)"
echo "  • socks5://ЛОГИН:ПАРОЛЬ@IP:ПОРТ"
echo "  • http://ЛОГИН:ПАРОЛЬ@IP:ПОРТ"
echo "  • IP:ПОРТ                (если без логина/пароля)"
echo ""

PROXY_TYPE=""
PROXY_HOST=""
PROXY_PORT=""
PROXY_USER=""
PROXY_PASS=""

parse_proxy_string() {
    local raw="$1"
    # Убираем пробелы по краям
    raw="$(printf '%s' "$raw" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
    PROXY_TYPE=""
    PROXY_HOST=""
    PROXY_PORT=""
    PROXY_USER=""
    PROXY_PASS=""

    if [[ -z "$raw" ]]; then
        return 1
    fi

    # Парсим через встроенный JXA (JavaScript for Automation) — без зависимостей и без проблем со спецсимволами
    local parsed
    parsed="$(RAW_PROXY="$raw" osascript -l JavaScript << 'JXA_EOF'
ObjC.import('Foundation');
var raw = ObjC.unwrap($.NSProcessInfo.processInfo.environment.objectForKey('RAW_PROXY')) || '';
raw = raw.trim();

var type = '';
var host = '';
var port = '';
var user = '';
var pass = '';

var schemeMatch = raw.match(/^(socks5h?|http|https):\/\/(.*)$/i);
if (schemeMatch) {
    var sc = schemeMatch[1].toLowerCase();
    type = sc.indexOf('http') === 0 ? 'http' : 'socks5';
    var rest = schemeMatch[2].replace(/\/.*$/, '');
    var atIdx = rest.lastIndexOf('@');
    var hostPort = rest;
    if (atIdx !== -1) {
        var auth = rest.slice(0, atIdx);
        hostPort = rest.slice(atIdx + 1);
        var cIdx = auth.indexOf(':');
        if (cIdx !== -1) {
            user = auth.slice(0, cIdx);
            pass = auth.slice(cIdx + 1);
        } else {
            user = auth;
        }
    }
    var hpIdx = hostPort.lastIndexOf(':');
    if (hpIdx !== -1) {
        host = hostPort.slice(0, hpIdx);
        port = hostPort.slice(hpIdx + 1);
    }
} else if (raw.indexOf('@') !== -1) {
    // Формат USER:PASS@IP:PORT
    var atIdx2 = raw.lastIndexOf('@');
    var auth2 = raw.slice(0, atIdx2);
    var hostPort2 = raw.slice(atIdx2 + 1);
    var cIdx2 = auth2.indexOf(':');
    if (cIdx2 !== -1) {
        user = auth2.slice(0, cIdx2);
        pass = auth2.slice(cIdx2 + 1);
    } else {
        user = auth2;
    }
    var hpIdx2 = hostPort2.lastIndexOf(':');
    if (hpIdx2 !== -1) {
        host = hostPort2.slice(0, hpIdx2);
        port = hostPort2.slice(hpIdx2 + 1);
    }
} else {
    // Формат IP:PORT или IP:PORT:USER:PASS (пароль может содержать ':')
    var parts = raw.split(':');
    if (parts.length === 2) {
        host = parts[0];
        port = parts[1];
    } else if (parts.length >= 4) {
        host = parts[0];
        port = parts[1];
        user = parts[2];
        pass = parts.slice(3).join(':');
    }
}

if (!host || !/^\d+$/.test(port) || Number(port) < 1 || Number(port) > 65535) {
    'INVALID';
} else {
    [type, host, port, user, pass].join('\t');
}
JXA_EOF
)"

    if [[ "$parsed" == "INVALID" || -z "$parsed" ]]; then
        return 1
    fi

    IFS=$'\t' read -r PROXY_TYPE PROXY_HOST PROXY_PORT PROXY_USER PROXY_PASS <<< "$parsed"
    return 0
}

test_proxy_connectivity() {
    local proto="$1"
    local curl_proto="$proto"
    [[ "$proto" == "socks5" ]] && curl_proto="socks5h"

    local url=""
    if [[ -n "$PROXY_USER" ]]; then
        url="${curl_proto}://${PROXY_HOST}:${PROXY_PORT}"
        curl -fsSL --max-time 12 -x "$url" --proxy-user "${PROXY_USER}:${PROXY_PASS}" "https://ipinfo.io/ip" 2>/dev/null || return 1
    else
        url="${curl_proto}://${PROXY_HOST}:${PROXY_PORT}"
        curl -fsSL --max-time 12 -x "$url" "https://ipinfo.io/ip" 2>/dev/null || return 1
    fi
}

check_ip_reputation() {
    local ip="$1"
    local raw_json
    raw_json="$(curl -fsSL --max-time 10 "http://proxycheck.io/v2/${ip}?vpn=3&asn=1&risk=1" 2>/dev/null || true)"
    if [[ -z "$raw_json" ]]; then
        warn "Не удалось проверить репутацию IP через proxycheck.io (сервис недоступен). Продолжаем."
        return 0
    fi

    local summary
    summary="$(RAW_JSON="$raw_json" TARGET_IP="$ip" osascript -l JavaScript << 'JXA_EOF'
ObjC.import('Foundation');
var raw = ObjC.unwrap($.NSProcessInfo.processInfo.environment.objectForKey('RAW_JSON')) || '';
var ip = ObjC.unwrap($.NSProcessInfo.processInfo.environment.objectForKey('TARGET_IP')) || '';
try {
    var d = JSON.parse(raw);
    var info = d[ip] || {};
    var risk = info.risk !== undefined ? Number(info.risk) : -1;
    var ptype = info.type || 'unknown';
    var isProxy = info.proxy || 'unknown';
    var country = info.country || '?';
    var provider = info.provider || info.organisation || '?';
    var asn = info.asn || '?';
    [risk, ptype, isProxy, country, asn, provider].join('\t');
} catch (e) {
    'ERR';
}
JXA_EOF
)"

    if [[ "$summary" == "ERR" || -z "$summary" ]]; then
        warn "Не удалось разобрать ответ proxycheck.io."
        return 0
    fi

    local risk ptype is_proxy country asn provider
    IFS=$'\t' read -r risk ptype is_proxy country asn provider <<< "$summary"

    echo "  Страна:    $country"
    echo "  Провайдер: $provider ($asn)"
    echo "  Тип:       $ptype | proxy/vpn: $is_proxy | risk: $risk"

    if [[ "$risk" -ge 30 || "$is_proxy" == "yes" ]]; then
        echo ""
        warn "ВНИМАНИЕ: У этого IP высокий риск ($risk) или тип '$ptype' (хостинг/VPN)."
        warn "Google почти наверняка заблокирует вход в Gemini (ошибка locationRejected)!"
        warn "Для Gemini нужен чистый статический ISP / Residential прокси с risk ≈ 0."
        local ans=""
        ask "Всё равно продолжить с этим прокси? [y/N]: " ans
        if [[ ! "$ans" =~ ^[YyДд]$ ]]; then
            return 1
        fi
    else
        ok "IP чистый (risk: $risk) — отлично подходит для Gemini и Antigravity!"
    fi
    return 0
}

while true; do
    RAW_INPUT=""
    ask "Прокси: " RAW_INPUT
    if ! parse_proxy_string "$RAW_INPUT"; then
        err "Не удалось распознать строку. Пример: 185.10.20.30:1080:user:pass"
        continue
    fi

    info "Проверяю подключение к ${PROXY_HOST}:${PROXY_PORT}..."
    DETECTED_IP=""
    if [[ -n "$PROXY_TYPE" ]]; then
        if DETECTED_IP="$(test_proxy_connectivity "$PROXY_TYPE")"; then
            ok "Прокси работает (${PROXY_TYPE})! Внешний IP: ${DETECTED_IP}"
        else
            err "Не удалось подключиться по ${PROXY_TYPE}. Проверьте IP, порт, логин и пароль."
            continue
        fi
    else
        if DETECTED_IP="$(test_proxy_connectivity "socks5")"; then
            PROXY_TYPE="socks5"
            ok "Прокси работает (SOCKS5)! Внешний IP: ${DETECTED_IP}"
        elif DETECTED_IP="$(test_proxy_connectivity "http")"; then
            PROXY_TYPE="http"
            ok "Прокси работает (HTTP)! Внешний IP: ${DETECTED_IP}"
        else
            err "Не удалось подключиться ни по SOCKS5, ни по HTTP. Проверьте данные прокси."
            continue
        fi
    fi

    DETECTED_IP="$(printf '%s' "$DETECTED_IP" | tr -d '[:space:]')"
    info "Проверяю «чистоту» IP ${DETECTED_IP} для Google..."
    if check_ip_reputation "$DETECTED_IP"; then
        break
    else
        echo ""
        info "Введите другой прокси:"
    fi
done

# ------------------------------------------------------------------------------
# Шаг 2. Выбор режима работы
# ------------------------------------------------------------------------------
step "Шаг 2/5. Как будем управлять прокси?"
echo "  [1] Автоматический режим + кнопка «Вкл / Выкл» на Рабочем столе (Рекомендуется)"
echo "      • Прокси запускается сам в фоне при включении Mac"
echo "      • На Рабочем столе будет простая иконка для включения и выключения (удобно перед VPN)"
echo "  [2] Режим через окно программы ProxyBridge (GUI)"
echo "      • Создаст готовый файл Google-Proxy.pbprofile на Рабочем столе для импорта в 1 клик"
echo ""

MODE_CHOICE=""
ask "Выберите вариант [1/2] (по умолчанию 1): " MODE_CHOICE
MODE_CHOICE="${MODE_CHOICE:-1}"
if [[ "$MODE_CHOICE" != "2" ]]; then
    MODE_CHOICE="1"
    ok "Выбран автоматический режим с кнопкой «Вкл / Выкл» на Рабочем столе."
else
    ok "Выбран режим с окном ProxyBridge (GUI)."
fi

# Запрашиваем права администратора один раз заранее
echo ""
info "Сейчас macOS попросит пароль от компьютера (нужен для установки ProxyBridge и настройки /etc/hosts)."
info "При вводе символы пароля не отображаются — это нормально, просто введите и нажмите Enter."
sudo -v

# ------------------------------------------------------------------------------
# Шаг 3. Установка ProxyBridge
# ------------------------------------------------------------------------------
step "Шаг 3/5. Установка ProxyBridge"

NEED_INSTALL=0
if [[ -d "/Applications/ProxyBridge.app" && -x "/usr/local/bin/proxybridge" ]]; then
    CUR_VER="$(/usr/local/bin/proxybridge --version 2>/dev/null || echo 'установлен')"
    ok "ProxyBridge уже установлен ($CUR_VER)."
else
    NEED_INSTALL=1
fi

if [[ "$NEED_INSTALL" -eq 1 ]]; then
    info "Ищу последнюю версию ProxyBridge для macOS на GitHub..."
    PKG_URL="$(osascript -l JavaScript << 'JXA_EOF' 2>/dev/null || true
ObjC.import('Foundation');
try {
    var url = $.NSURL.URLWithString('https://api.github.com/repos/InterceptSuite/ProxyBridge/releases?per_page=25');
    var data = $.NSData.dataWithContentsOfURL(url);
    if (!data) { ''; }
    else {
        var str = ObjC.unwrap($.NSString.alloc.initWithDataEncoding(data, $.NSUTF8StringEncoding));
        var releases = JSON.parse(str);
        var found = '';
        for (var i = 0; i < releases.length; i++) {
            var assets = releases[i].assets || [];
            for (var j = 0; j < assets.length; j++) {
                var name = assets[j].name || '';
                if (/\.pkg$/i.test(name)) {
                    found = assets[j].browser_download_url;
                    break;
                }
            }
            if (found) break;
        }
        found;
    }
} catch (e) { ''; }
JXA_EOF
)"

    if [[ -z "$PKG_URL" ]]; then
        PKG_URL="$FALLBACK_PKG_URL"
    fi

    TMP_PKG="$(mktemp /tmp/ProxyBridge-XXXXXX.pkg)"
    info "Скачиваю ProxyBridge..."
    curl -fL --progress-bar "$PKG_URL" -o "$TMP_PKG"
    info "Устанавливаю ProxyBridge в /Applications..."
    sudo installer -pkg "$TMP_PKG" -target /
    rm -f "$TMP_PKG"

    if [[ -x "/usr/local/bin/proxybridge" ]]; then
        ok "ProxyBridge успешно установлен!"
    else
        err "Не удалось найти /usr/local/bin/proxybridge после установки."
        exit 1
    fi
fi

# ------------------------------------------------------------------------------
# Шаг 4. Генерация профиля .pbprofile и настройка /etc/hosts
# ------------------------------------------------------------------------------
step "Шаг 4/5. Создание профиля, правил и настройка DNS (/etc/hosts)"

mkdir -p "$CONFIG_DIR"
chmod 700 "$CONFIG_DIR"

# Генерируем точный macOS .pbprofile через JXA (100% валидный JSON)
PB_TYPE="$PROXY_TYPE" \
PB_HOST="$PROXY_HOST" \
PB_PORT="$PROXY_PORT" \
PB_USER="$PROXY_USER" \
PB_PASS="$PROXY_PASS" \
osascript -l JavaScript << 'JXA_EOF' > "$PROFILE_PATH"
ObjC.import('Foundation');
var env = $.NSProcessInfo.processInfo.environment;
function g(k) { var v = env.objectForKey(k); return v ? ObjC.unwrap(v) : ''; }

var proxy = {
    id: 'google-isp-proxy',
    name: 'Google ISP Proxy',
    type: g('PB_TYPE'),
    host: g('PB_HOST'),
    port: Number(g('PB_PORT')),
    sendDomain: true
};
if (g('PB_USER')) {
    proxy.username = g('PB_USER');
    proxy.password = g('PB_PASS');
}

var profile = {
    name: 'Google-Proxy',
    defaultProxyId: 'google-isp-proxy',
    dnsEnabled: true,
    closeToMenuBar: true,
    runAtStartup: false,
    trafficLoggingEnabled: false,
    proxyConfigs: [proxy],
    proxyRules: [
        {
            localId: 'gp-rule-01',
            name: 'Antigravity IDE via proxy',
            processNames: 'Antigravity;Antigravity Helper;Antigravity Helper (GPU);Antigravity Helper (Renderer);Antigravity Helper (Plugin);language_server;com.google.antigravity;/Applications/Antigravity.app/*',
            targetHosts: '*',
            targetPorts: '*',
            protocol: 'TCP',
            action: 'DEFAULT',
            enabled: true,
            includeLocalhost: false
        },
        {
            localId: 'gp-rule-02',
            name: 'Antigravity UDP block (force TCP via proxy)',
            processNames: 'Antigravity;Antigravity Helper;Antigravity Helper (GPU);Antigravity Helper (Renderer);Antigravity Helper (Plugin);language_server;com.google.antigravity;/Applications/Antigravity.app/*',
            targetHosts: '*',
            targetPorts: '*',
            protocol: 'UDP',
            action: 'BLOCK',
            enabled: true,
            includeLocalhost: false
        },
        {
            localId: 'gp-rule-03',
            name: 'Gemini app via proxy',
            processNames: 'Gemini;GeminiAppLauncher;agy;com.google.GeminiMacOS;/Applications/Gemini.app/*',
            targetHosts: '*',
            targetPorts: '*',
            protocol: 'TCP',
            action: 'DEFAULT',
            enabled: true,
            includeLocalhost: false
        },
        {
            localId: 'gp-rule-04',
            name: 'Gemini UDP block (force TCP via proxy)',
            processNames: 'Gemini;GeminiAppLauncher;agy;com.google.GeminiMacOS;/Applications/Gemini.app/*',
            targetHosts: '*',
            targetPorts: '*',
            protocol: 'UDP',
            action: 'BLOCK',
            enabled: true,
            includeLocalhost: false
        },
        {
            localId: 'gp-rule-05',
            name: 'Gemini WebView via proxy (Google only)',
            processNames: 'com.apple.WebKit.Networking',
            targetHosts: 'google.com;*.google.com;googleapis.com;*.googleapis.com;gstatic.com;*.gstatic.com;googleusercontent.com;*.googleusercontent.com;*.google',
            targetPorts: '80;443',
            protocol: 'TCP',
            action: 'DEFAULT',
            enabled: true,
            includeLocalhost: false
        },
        {
            localId: 'gp-rule-06',
            name: 'Gemini WebView UDP block (force TCP)',
            processNames: 'com.apple.WebKit.Networking',
            targetHosts: '*',
            targetPorts: '*',
            protocol: 'UDP',
            action: 'BLOCK',
            enabled: true,
            includeLocalhost: false
        }
    ]
};

JSON.stringify(profile, null, 2);
JXA_EOF

chmod 600 "$PROFILE_PATH"
ok "Профиль сохранён в $PROFILE_PATH (доступ только вашему пользователю)."

# Скрипт-обёртка для запуска ProxyBridge CLI (используется LaunchAgent)
cat << 'EOF' > "$RUNNER_PATH"
#!/usr/bin/env bash
set -euo pipefail
PROFILE="$HOME/.google-proxy/google-proxy.pbprofile"

# Если вдруг открыто GUI-окно ProxyBridge — аккуратно закрываем, иначе конфликт за сетевое расширение
if pgrep -x "ProxyBridge" >/dev/null 2>&1; then
    osascript -e 'tell application "ProxyBridge" to quit' >/dev/null 2>&1 || true
    sleep 1
fi

exec /usr/local/bin/proxybridge --profile - --verbose 1 < "$PROFILE"
EOF
chmod 700 "$RUNNER_PATH"

# Устанавливаем утилиту управления /usr/local/bin/google-proxy
TMP_MGR="$(mktemp /tmp/google-proxy-XXXXXX)"
cat << 'MGR_EOF' > "$TMP_MGR"
#!/usr/bin/env bash
set -euo pipefail

CONFIG_DIR="$HOME/.google-proxy"
PROFILE_PATH="$CONFIG_DIR/google-proxy.pbprofile"
RUNNER_PATH="$CONFIG_DIR/run-proxybridge.sh"
LOG_FILE="$CONFIG_DIR/proxybridge.log"
ERR_FILE="$CONFIG_DIR/proxybridge.err.log"
PLIST_LABEL="com.google-proxy.bridge"
PLIST_PATH="$HOME/Library/LaunchAgents/${PLIST_LABEL}.plist"
DESKTOP_APP="$HOME/Desktop/Google Proxy (Вкл-Выкл).app"
HOSTS_START="# >>> GOOGLE-PROXY-DNS-START >>>"
HOSTS_END="# <<< GOOGLE-PROXY-DNS-END <<<"

UID_NUM="$(id -u)"

is_running() {
    pgrep -f "ProxyBridge --cli" >/dev/null 2>&1 || pgrep -f "/usr/local/bin/proxybridge" >/dev/null 2>&1
}

write_plist() {
    mkdir -p "$HOME/Library/LaunchAgents"
    cat << PLIST > "$PLIST_PATH"
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>${PLIST_LABEL}</string>
    <key>ProgramArguments</key>
    <array>
        <string>/bin/bash</string>
        <string>${RUNNER_PATH}</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <true/>
    <key>StandardOutPath</key>
    <string>${LOG_FILE}</string>
    <key>StandardErrorPath</key>
    <string>${ERR_FILE}</string>
</dict>
</plist>
PLIST
}

cmd_on() {
    if [[ ! -f "$PROFILE_PATH" ]]; then
        echo "Профиль не найден: $PROFILE_PATH. Запустите установщик заново." >&2
        exit 1
    fi
    # Закрываем GUI-версию ProxyBridge, чтобы не было конфликта
    if pgrep -x "ProxyBridge" >/dev/null 2>&1; then
        osascript -e 'tell application "ProxyBridge" to quit' >/dev/null 2>&1 || true
        sleep 1
    fi
    write_plist
    : > "$LOG_FILE"
    : > "$ERR_FILE"
    launchctl bootout "gui/${UID_NUM}/${PLIST_LABEL}" >/dev/null 2>&1 || true
    launchctl bootstrap "gui/${UID_NUM}" "$PLIST_PATH"
    sleep 1
    if is_running; then
        echo "ON"
    else
        echo "STARTING"
    fi
}

cmd_off() {
    launchctl bootout "gui/${UID_NUM}/${PLIST_LABEL}" >/dev/null 2>&1 || true
    rm -f "$PLIST_PATH"
    pkill -TERM -f "ProxyBridge --cli" >/dev/null 2>&1 || true
    sleep 1
    echo "OFF"
}

cmd_toggle() {
    if is_running; then
        cmd_off
    else
        cmd_on
    fi
}

cmd_restart_apps() {
    local restarted=""
    if pgrep -f "/Applications/Gemini.app" >/dev/null 2>&1; then
        osascript -e 'tell application "Gemini" to quit' >/dev/null 2>&1 || true
        sleep 1
        pkill -f "/Applications/Gemini.app" >/dev/null 2>&1 || true
        env -u ELECTRON_RUN_AS_NODE open -a "/Applications/Gemini.app" >/dev/null 2>&1 || true
        restarted="${restarted}Gemini "
    fi
    if pgrep -f "/Applications/Antigravity.app" >/dev/null 2>&1; then
        osascript -e 'tell application "Antigravity" to quit' >/dev/null 2>&1 || true
        sleep 1
        pkill -f "/Applications/Antigravity.app" >/dev/null 2>&1 || true
        env -u ELECTRON_RUN_AS_NODE open -a "/Applications/Antigravity.app" >/dev/null 2>&1 || true
        restarted="${restarted}Antigravity "
    fi
    if [[ -n "$restarted" ]]; then
        echo "Перезапущено: $restarted"
    else
        echo "Приложения Gemini/Antigravity не были запущены."
    fi
}

resolve_doh() {
    local domain="$1"
    local fallback="$2"
    local resp ip
    resp="$(curl -fsSL --max-time 4 "https://1.1.1.1/dns-query?name=${domain}&type=A" -H 'accept: application/dns-json' 2>/dev/null || true)"
    if [[ -n "$resp" ]]; then
        ip="$(RAW_RESP="$resp" osascript -l JavaScript << 'JXA' 2>/dev/null || true
ObjC.import('Foundation');
var raw = ObjC.unwrap($.NSProcessInfo.processInfo.environment.objectForKey('RAW_RESP')) || '';
try {
    var d = JSON.parse(raw);
    var ans = d.Answer || [];
    var out = '';
    for (var i = 0; i < ans.length; i++) {
        if (ans[i].type === 1 && /^\d+\.\d+\.\d+\.\d+$/.test(ans[i].data)) {
            out = ans[i].data;
            break;
        }
    }
    out;
} catch (e) { ''; }
JXA
)"
        if [[ -n "$ip" ]]; then
            echo "$ip"
            return 0
        fi
    fi
    echo "$fallback"
}

cmd_update_hosts() {
    # Требуются права root (либо sudo, либо запуск через osascript with administrator privileges)
    if [[ "$EUID" -ne 0 ]]; then
        exec sudo "$0" update-hosts
    fi

    if [[ ! -f /etc/hosts.google-proxy.bak ]]; then
        cp /etc/hosts /etc/hosts.google-proxy.bak
    fi

    local domains=(
        "accounts.google.com|64.233.162.84"
        "oauth2.googleapis.com|173.194.221.95"
        "www.googleapis.com|172.217.112.4"
        "robinfrontend-pa.googleapis.com|142.251.152.1"
        "play.googleapis.com|172.217.117.4"
        "www.google.com|142.251.157.119"
        "www.gstatic.com|142.251.152.120"
        "lh3.google.com|64.233.162.101"
        "lh3.googleusercontent.com|142.251.156.13"
        "ogads-pa.clients6.google.com|64.233.164.95"
        "waa-pa.clients6.google.com|142.250.150.95"
        "clients1.google.com|64.233.162.139"
        "play.google.com|142.251.153.7"
        "people-pa.googleapis.com|172.217.113.4"
        "generativelanguage.googleapis.com|172.217.112.4"
        "daily-cloudcode-pa.googleapis.com|172.217.112.4"
        "cloudcode-pa.googleapis.com|172.217.112.4"
    )

    local tmp_hosts
    tmp_hosts="$(mktemp /tmp/hosts-google-proxy-XXXXXX)"
    awk -v s="$HOSTS_START" -v e="$HOSTS_END" '
        $0 == s { skip=1; next }
        $0 == e { skip=0; next }
        !skip { print }
    ' /etc/hosts > "$tmp_hosts"

    {
        echo ""
        echo "$HOSTS_START"
        for entry in "${domains[@]}"; do
            local dom="${entry%%|*}"
            local fb="${entry##*|}"
            local ip
            ip="$(resolve_doh "$dom" "$fb")"
            printf "%s %s\n" "$ip" "$dom"
        done
        echo "$HOSTS_END"
    } >> "$tmp_hosts"

    cat "$tmp_hosts" > /etc/hosts
    rm -f "$tmp_hosts"
    dscacheutil -flushcache >/dev/null 2>&1 || true
    killall -HUP mDNSResponder >/dev/null 2>&1 || true
    echo "Записи DNS в /etc/hosts обновлены (17 доменов Google)."
}

cmd_clean_hosts() {
    if [[ "$EUID" -ne 0 ]]; then
        exec sudo "$0" clean-hosts
    fi
    local tmp_hosts
    tmp_hosts="$(mktemp /tmp/hosts-google-proxy-XXXXXX)"
    awk -v s="$HOSTS_START" -v e="$HOSTS_END" '
        $0 == s { skip=1; next }
        $0 == e { skip=0; next }
        !skip { print }
    ' /etc/hosts > "$tmp_hosts"
    cat "$tmp_hosts" > /etc/hosts
    rm -f "$tmp_hosts"
    dscacheutil -flushcache >/dev/null 2>&1 || true
    killall -HUP mDNSResponder >/dev/null 2>&1 || true
}

cmd_status() {
    if is_running; then
        echo "Прокси (авто-режим): ВКЛЮЧЕН"
    elif pgrep -x "ProxyBridge" >/dev/null 2>&1; then
        echo "Прокси (окно ProxyBridge GUI): ЗАПУЩЕН"
    else
        echo "Прокси: ВЫКЛЮЧЕН"
    fi

    if grep -q "$HOSTS_START" /etc/hosts 2>/dev/null; then
        echo "DNS (/etc/hosts): настроен (17 доменов)"
    else
        echo "DNS (/etc/hosts): не настроен"
    fi

    if [[ -f "$PROFILE_PATH" ]]; then
        local info_line
        info_line="$(PROF_PATH="$PROFILE_PATH" osascript -l JavaScript << 'JXA' 2>/dev/null || true
ObjC.import('Foundation');
var p = ObjC.unwrap($.NSProcessInfo.processInfo.environment.objectForKey('PROF_PATH'));
var str = ObjC.unwrap($.NSString.stringWithContentsOfFileEncodingError(p, $.NSUTF8StringEncoding, null));
var d = JSON.parse(str);
var c = (d.proxyConfigs || [])[0] || {};
[c.type || '', c.host || '', c.port || '', c.username || '', c.password || ''].join('\t');
JXA
)"
        local pt ph pp pu pw
        IFS=$'\t' read -r pt ph pp pu pw <<< "$info_line"
        local cp="$pt"
        [[ "$pt" == "socks5" ]] && cp="socks5h"
        local ext_ip=""
        if [[ -n "$pu" ]]; then
            ext_ip="$(curl -fsSL --max-time 8 -x "${cp}://${ph}:${pp}" --proxy-user "${pu}:${pw}" "https://ipinfo.io/ip" 2>/dev/null || true)"
        else
            ext_ip="$(curl -fsSL --max-time 8 -x "${cp}://${ph}:${pp}" "https://ipinfo.io/ip" 2>/dev/null || true)"
        fi
        if [[ -n "$ext_ip" ]]; then
            echo "Проверка сервера прокси: OK (IP: ${ext_ip})"
        else
            echo "Проверка сервера прокси: ОШИБКА (сервер не отвечает)"
        fi
    fi
}

cmd_uninstall() {
    echo "Останавливаю прокси..."
    cmd_off >/dev/null 2>&1 || true
    echo "Очищаю /etc/hosts..."
    sudo "$0" clean-hosts
    rm -rf "$CONFIG_DIR"
    rm -rf "$DESKTOP_APP"
    rm -f "$HOME/Desktop/Google-Proxy.pbprofile"
    echo "Удаляю /usr/local/bin/google-proxy..."
    sudo rm -f /usr/local/bin/google-proxy
    echo "Готово! Настройки Google Proxy полностью удалены (саму программу ProxyBridge при желании можно удалить из Программ)."
}

case "${1:-status}" in
    on)           cmd_on ;;
    off)          cmd_off ;;
    toggle)       cmd_toggle ;;
    is-on)        is_running && echo "ON" || echo "OFF" ;;
    status)       cmd_status ;;
    update-hosts) cmd_update_hosts ;;
    clean-hosts)  cmd_clean_hosts ;;
    restart-apps) cmd_restart_apps ;;
    uninstall)    cmd_uninstall ;;
    *)
        echo "Использование: google-proxy [on|off|toggle|status|update-hosts|restart-apps|uninstall]"
        exit 1
        ;;
esac
MGR_EOF

sudo mkdir -p /usr/local/bin
sudo mv "$TMP_MGR" "$MANAGER_BIN"
sudo chmod 755 "$MANAGER_BIN"
ok "Установлена команда управления: google-proxy"

info "Получаю свежие IP для 17 доменов Google и записываю в /etc/hosts..."
sudo "$MANAGER_BIN" update-hosts
ok "DNS (/etc/hosts) настроен! Резервная копия сохранена в /etc/hosts.google-proxy.bak."

# ------------------------------------------------------------------------------
# Шаг 5. Запуск и создание иконки «Вкл / Выкл» на Рабочем столе
# ------------------------------------------------------------------------------
step "Шаг 5/5. Финальная настройка и ярлык на Рабочем столе"

if [[ "$MODE_CHOICE" == "1" ]]; then
    # Компилируем нативное macOS-приложение «Google Proxy (Вкл-Выкл).app» на Рабочем столе
    TMP_AS="$(mktemp /tmp/google-proxy-app-XXXXXX.applescript)"
    cat << 'AS_EOF' > "$TMP_AS"
set proxyState to do shell script "/usr/local/bin/google-proxy is-on"

if proxyState is "ON" then
    set res to display dialog "🟢 Google Proxy сейчас ВКЛЮЧЕН." & return & return & "Gemini и Antigravity работают через прокси." & return & "Перед включением обычного VPN нажмите «Выключить»." buttons {"Закрыть", "Обновить IP", "Выключить (для VPN)"} default button "Выключить (для VPN)" with title "Google Proxy"
    set btn to button returned of res
    if btn is "Выключить (для VPN)" then
        do shell script "/usr/local/bin/google-proxy off"
        set r2 to display dialog "⚪ Google Proxy ВЫКЛЮЧЕН." & return & return & "Теперь можно спокойно включать VPN." & return & "Перезапустить Gemini и Antigravity?" buttons {"Не сейчас", "Перезапустить"} default button "Перезапустить" with title "Google Proxy"
        if button returned of r2 is "Перезапустить" then
            do shell script "/usr/local/bin/google-proxy restart-apps"
        end if
    else if btn is "Обновить IP" then
        try
            do shell script "/usr/local/bin/google-proxy update-hosts" with administrator privileges
            display dialog "✔ IP-адреса доменов Google успешно обновлены." buttons {"OK"} default button "OK" with title "Google Proxy"
        on error errMsg
            display dialog "Не удалось обновить IP: " & errMsg buttons {"OK"} default button "OK" with title "Google Proxy"
        end try
    end if
else
    set res to display dialog "⚪ Google Proxy сейчас ВЫКЛЮЧЕН." & return & return & "Сейчас можно пользоваться обычным VPN." & return & "Когда выключите VPN — нажмите «Включить прокси»." buttons {"Закрыть", "Проверить", "Включить прокси"} default button "Включить прокси" with title "Google Proxy"
    set btn to button returned of res
    if btn is "Включить прокси" then
        do shell script "/usr/local/bin/google-proxy on"
        set r2 to display dialog "🟢 Google Proxy ВКЛЮЧЕН!" & return & return & "Перезапустить Gemini и Antigravity, чтобы они подключились через прокси?" buttons {"Не сейчас", "Перезапустить"} default button "Перезапустить" with title "Google Proxy"
        if button returned of r2 is "Перезапустить" then
            do shell script "/usr/local/bin/google-proxy restart-apps"
        end if
    else if btn is "Проверить" then
        set statusText to do shell script "/usr/local/bin/google-proxy status"
        display dialog statusText buttons {"OK"} default button "OK" with title "Статус Google Proxy"
    end if
end if
AS_EOF

    rm -rf "$DESKTOP_APP"
    osacompile -o "$DESKTOP_APP" "$TMP_AS"
    rm -f "$TMP_AS"
    ok "На Рабочем столе создана кнопка: «Google Proxy (Вкл-Выкл).app»"

    info "Запускаю Google Proxy в фоновом режиме..."
    "$MANAGER_BIN" on >/dev/null || true
    sleep 3

    # Проверяем, не ждёт ли macOS однократного одобрения сетевого расширения
    if grep -qiE "approv|System Settings|Privacy|extension.*pending|waiting" "$LOG_FILE" "$ERR_FILE" 2>/dev/null; then
        echo ""
        warn "ВАЖНО (нужно сделать 1 раз на новом Mac):"
        echo "  macOS требует разрешить сетевое расширение ProxyBridge."
        echo "  1. Сейчас откроются «Системные настройки → Конфиденциальность и безопасность»."
        echo "  2. Пролистайте чуть ниже и нажмите «Разрешить» (Allow) напротив ProxyBridge."
        echo "  3. Если появится системное окно «Allow ProxyBridge to filter network content» — нажмите «Разрешить»."
        echo ""
        open "x-apple.systempreferences:com.apple.preference.security" 2>/dev/null || true
        DUMMY=""
        ask "Как только нажмёте «Разрешить» — нажмите Enter здесь: " DUMMY
        "$MANAGER_BIN" on >/dev/null || true
        sleep 2
    fi

    "$MANAGER_BIN" restart-apps || true
else
    # GUI режим: кладём готовый профиль на Рабочий стол
    cp "$PROFILE_PATH" "$HOME/Desktop/Google-Proxy.pbprofile"
    chmod 600 "$HOME/Desktop/Google-Proxy.pbprofile"
    ok "Готовый файл профиля создан на Рабочем столе: Google-Proxy.pbprofile"
    info "Открываю ProxyBridge..."
    env -u ELECTRON_RUN_AS_NODE open -a "/Applications/ProxyBridge.app" 2>/dev/null || true
    echo ""
    echo "Что осталось сделать в окне ProxyBridge (1 раз):"
    echo "  1. Если macOS попросит разрешить сетевое расширение — нажмите «Разрешить»."
    echo "  2. В ProxyBridge нажмите меню Profile → Import Profile (или Import) и выберите"
    echo "     файл Google-Proxy.pbprofile с Рабочего стола."
    echo "  3. Перезапустите Gemini и Antigravity."
fi

# ------------------------------------------------------------------------------
# Итог
# ------------------------------------------------------------------------------
echo ""
printf "${GREEN}${BOLD}══════════════════════════════════════════════════════════════${NC}\n"
printf "${GREEN}${BOLD}  ✔ ГОТОВО! Настройка завершена.${NC}\n"
printf "${GREEN}${BOLD}══════════════════════════════════════════════════════════════${NC}\n"
echo ""
if [[ "$MODE_CHOICE" == "1" ]]; then
    echo "Как пользоваться дальше:"
    echo "  • Прокси уже работает и будет сам включаться при запуске Mac."
    echo "  • Если нужно включить обычный VPN:"
    echo "      1. Дважды кликните «Google Proxy (Вкл-Выкл)» на Рабочем столе → «Выключить (для VPN)»."
    echo "      2. Пользуйтесь VPN. Когда выключите VPN — так же включите прокси обратно."
    echo "  • В терминале доступны команды: google-proxy status | on | off | update-hosts | uninstall"
else
    echo "Как пользоваться дальше:"
    echo "  • Импортируйте Google-Proxy.pbprofile в ProxyBridge (файл лежит на Рабочем столе)."
    echo "  • Когда включаете VPN — снимайте галочки с правил в ProxyBridge."
    echo "  • В терминале доступны команды: google-proxy status | update-hosts | uninstall"
fi
echo ""
echo "Если ещё не входили в аккаунт — откройте Gemini и Antigravity и пройдите вход в Google."
echo ""
