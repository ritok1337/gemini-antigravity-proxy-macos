# Runbook для AI-агента: настройка Gemini.app и Antigravity через прокси на macOS

Документ для автономного агента (Kimi/Claude/др.), которому пользователь поручил повторить эту настройку. Содержит команды, подводные камни и критерии проверки. Написан по факту успешной настройки (декабрь 2026, macOS, ProxyBridge, Gemini.app, Antigravity v2.38.0).

## Цель

Трафик Gemini.app и Antigravity → через заданный SOCKS5/HTTP-прокси; UDP → блок; DNS → статически через `/etc/hosts`; остальная система напрямую. Пользователь в РФ, аккаунт Google нормальный, проблема только в geo/IP-фильтрах Google.

## Инварианты (что должно быть истиной в конце)

1. `curl -x socks5h://USER:PASS@IP:PORT https://ipinfo.io/ip` возвращает IP прокси.
2. Репутация IP: `curl "http://proxycheck.io/v2/<IP>?vpn=3&asn=1&risk=1"` → `risk` ≈ 0, тип ISP/Business. **Если хостинг (risk > 30) — не трать время, Gemini.app всё равно не пустит (locationRejected). Проси другой прокси.**
3. В ProxyBridge 6 правил (см. `ProxyBridge-Rules.json`), все enabled, action=DEFAULT, DEFAULT указывает на целевой прокси.
4. `/etc/hosts` содержит 17 записей Google-доменов (список ниже).
5. Проверка: Gemini.app входит в аккаунт; в логе `~/Library/Caches/com.google.GeminiMacOS/Logs/diagnostic*.log` есть `signinStatus=signedIn`, нет свежих `locationRejected`.
6. Проверка: в Antigravity селектор моделей показывает модели (скриншот окна), `language_server` имеет TCP-соединения к 172.217.112.4:443 и 173.194.221.95:443.

## Критические подводные камни (порядок важен)

### 1. ELECTRON_RUN_AS_NODE — не убивай приложения своей средой

В shell среде агента (если агент сам работает в Electron-приложении) переменная `ELECTRON_RUN_AS_NODE=1` **наследуется через `open -a`**, и любой запускаемый Electron-софт (Antigravity, Gemini) стартует как чистый Node.js и мгновенно завершается с кодом 0, без краш-логов. Симптом: launchd пишет `EXITED, code = 0`.

**Всегда:** `env -u ELECTRON_RUN_AS_NODE open -a "/Applications/Antigravity.app"`.

У пользователя в launchd этой переменной нет (`launchctl getenv ELECTRON_RUN_AS_NODE` пуст) — проблема только в среде агента. Не «чините систему», это артефакт вашего запуска.

### 2. Репутация IP — первопричина №1

Сначала докажи, что прокси живой и чистый (критерии выше), и только потом настраивай остальное. Типичная ловушка: сайт gemini.google.com через прокси работает, а нативное приложение отклоняет вход — для приложений Google проверяет жёстче. Хостинговые ASN (PQ.Hosting, Clouvider и т.п.) = locationRejected.

### 3. UDP-блок убивает DNS

Правила `UDP → BLOCK` нужны (иначе QUIC уходит мимо прокси и Google видит RU IP), но DNS (UDP:53) этих процессов умирает вместе с ним. Отсюда обязательный `/etc/hosts`. Без записей Antigravity показывает «No models available» + `context deadline exceeded`, а Gemini — бесконечную загрузку.

Записи (добавлять `sudo tee -a /etc/hosts`, sudo требует пароль — **проси пользователя выполнить, сам не можешь**):

```
64.233.162.84 accounts.google.com
173.194.221.95 oauth2.googleapis.com
172.217.112.4 www.googleapis.com
142.251.152.1 robinfrontend-pa.googleapis.com
172.217.117.4 play.googleapis.com
142.251.157.119 www.google.com
142.251.152.120 www.gstatic.com
64.233.162.101 lh3.google.com
142.251.156.13 lh3.googleusercontent.com
64.233.164.95 ogads-pa.clients6.google.com
142.250.150.95 waa-pa.clients6.google.com
64.233.162.139 clients1.google.com
142.251.153.7 play.google.com
172.217.113.4 people-pa.googleapis.com
172.217.112.4 generativelanguage.googleapis.com
172.217.112.4 daily-cloudcode-pa.googleapis.com
172.217.112.4 cloudcode-pa.googleapis.com
```

Обновление устаревших IP — через DoH: `curl -s "https://1.1.1.1/dns-query?name=DOMAIN&type=A" -H 'accept: application/dns-json'`.

### 4. ProxyBridge: нюансы управления

- Правила импортируются через кнопку Import (JSON формата `ProxyBridge-Rules.json`). action: `DEFAULT` = прокси по умолчанию из Proxy Settings; `BLOCK`; либо имя конкретного прокси.
- Имена процессов в правилах: Antigravity = `Antigravity;...;language_server;com.google.antigravity;/Applications/Antigravity.app/*`; Gemini = `Gemini;GeminiAppLauncher;agy;com.google.GeminiMacOS;/Applications/Gemini.app/*`; окно логина Gemini = системный `com.apple.WebKit.Networking` (правило с targetHosts только гуглодоменов, порты `80;443`).
- **В логе ProxyBridge фильтр по «Antigravity» не показывает записи `language_server`** — ищи отдельно фильтром `language_server`. Записи вида `[TCP] language_server → 173.194.221.95:443 → SOCKS5 ...` = правило работает.
- Computer-Use по ProxyBridge: основная таблица правил доступна по AX (кнопки Edit/Import, чекбоксы). Диалог Edit Rule — SwiftUI-sheet с **пустым AX-деревом**: только скриншоты + координатные клики. Координаты — в пикселях последнего скриншота этого window_id, обязательно передавай свежий `screenshot_id` (протухает после наблюдений других окон). Клик «does not move the real pointer» — курсор на скриншоте пользовательский, не ориентир. Sheet может быть «occluded» — клики не доходят; проще попросить пользователя поменять прокси в Edit-диалоге руками (30 секунд) или закрыть диалог клавишей Escape через `pressKey`.
- Смену прокси в правиле проверяй AX-чтением таблицы (текст ячейки Action), не по отсутствию диалога.

### 5. После смены правил — перезапуск приложений

Правила применяются к новым соединениям; `language_server` держит long-lived TCP. Всегда полный перезапуск: `osascript -e 'tell application "Antigravity" to quit'`, `pkill -f "Antigravity.app"`, запуск с `env -u` (см. п.1). Модели подтягиваются 30–60 сек после старта.

### 6. Правило совместного использования VPN

Пользователь периодически включает VPN. Договорённость: VPN вкл → правила ProxyBridge выкл (снять галочки), VPN выкл → вкл. Двойной слой (VPN + прокси) = риск блокировки со стороны Google. Обязательно донеси это до пользователя в финальном ответе.

## Порядок действий (чеклист)

1. Проверить прокси curl-ом + proxycheck.io. Плохой IP → стоп, к пользователю за другим.
2. Попросить пользователя добавить прокси в ProxyBridge (Proxy → Proxy Settings) и назначить Default. Меню-бар через CU недоступен — это ручной шаг.
3. Импортировать `ProxyBridge-Rules.json` (Import → файл лежит рядом с этим runbook). Проверить AX-чтением: 6 правил, все enabled.
4. Дать пользователю sudo-команду для `/etc/hosts` (п.3). Проверить `tail /etc/hosts`.
5. Перезапустить оба приложения (с `env -u ELECTRON_RUN_AS_NODE`).
6. Верификация Gemini: лог `ls -t ~/Library/Caches/com.google.GeminiMacOS/Logs/diagnostic*.log | head -1` → искать `signedIn` / `locationRejected` / `Transport error`.
7. Верификация Antigravity: `lsof -a -p $(pgrep -f bin/language_server | head -1) -i -nP | grep -v 127.0.0.1` — соединения к :443 гугловых IP; скриншот окна — селектор моделей не «No Model Selected».
8. Финальным сообщением: что работает, правило VPN, напоминание про манибек за неудачные прокси.

## Чего НЕ делать

- Не включать системный прокси macOS — задача точечная, per-app.
- Не отключать UDP-блоки ради «починить DNS» — это вернёт QUIC-утечку. DNS чинится через hosts.
- Не пытаться чинить «Antigravity не запускается» переустановкой — сначала проверь `ELECTRON_RUN_AS_NODE` в своей среде (п.1).
- Не убивать `agy`/`language_server` без нужды: Gemini.app и Antigravity несут свои копии этих бинарей, конфликт синглтона не подтверждён.
- Не хранить пароли прокси в открытом виде в ответах пользователю — они уже в его ProxyBridge.
