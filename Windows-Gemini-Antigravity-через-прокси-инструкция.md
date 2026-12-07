# Gemini и Antigravity на Windows через прокси (без VPN)

Windows-версия схемы: приложения **Gemini** (официальное приложение с gemini.google/desktop) и **Antigravity IDE** пускают трафик через отдельный прокси, остальная система — напрямую. VPN не нужен.

Аналог macOS-инструкции (`Google-Gemini-Antigravity-через-прокси-инструкция.md`), только вместо ProxyBridge используем **Proxifier** + брандмауэр Windows.

---

## Почему такая конструкция (кратко)

- Google проверяет вход в **нативных** приложениях жёстче, чем в браузере. Хостинговый IP прокси = `locationRejected` / «недоступен для этого аккаунта».
- Приложения лезут через QUIC (UDP) мимо прокси → Google видит реальный IP. UDP надо блокировать (на Windows это делает брандмауэр — у Proxifier UDP-проксирования нет, он только TCP).

## Что понадобится

1. **Прокси со «чистым» IP** — те же требования, что и на macOS:
   - Статический **ISP / residential**, не хостинг.
   - Проверка: открой `http://proxycheck.io/v2/<IP>?vpn=3&asn=1&risk=1` в браузере — нужен `risk` ≈ 0, `proxy/vpn: no`.
   - Проверено: proxys.world (proxys.io), тариф «Статические ISP», SOCKS5.
2. **Proxifier** (proxifier.com) — 31 день триала, потом $39.95. Бесплатная альтернатива — **ProxiFyre** (github.com/wiresock/proxifyre), но настройка через JSON, ниже есть заметка.
3. Приложения Gemini (gemini.google/desktop) и Antigravity.

## Шаг 1. Проверить прокси

PowerShell:

```powershell
curl.exe -x socks5h://ЛОГИН:ПАРОЛЬ@IP:ПОРТ https://ipinfo.io/ip
```

Должен вернуться IP прокси. Не работает SOCKS — попробуй HTTP: `-x http://ЛОГИН:ПАРОЛЬ@IP:ПОРТ`.

## Шаг 2. Настроить Proxifier

1. **Profile → Proxy Servers → Add**: тип **SOCKS Version 5**, адрес, порт, включить Authentication, логин/пароль. Кнопка **Check** — должна сказать OK.
2. **Profile → Name Resolution**: включить **Resolve hostnames through proxy**. Это важно: DNS-запросы проксируемых приложений уйдут через прокси, и править `hosts` не понадобится (на macOS без этого пришлось прописывать 17 доменов вручную).
3. **Profile → Proxification Rules**. Правила читаются сверху вниз. Добавь:

| # | Name | Applications | Target hosts | Ports | Action |
|---|------|--------------|--------------|-------|--------|
| 1 | Localhost | — | localhost; 127.0.0.1; ::1 | Any | Direct |
| 2 | Antigravity | `Antigravity.exe; language_server.exe` | Any | Any | твой прокси |
| 3 | Gemini | `Gemini.exe` | Any | Any | твой прокси |
| 4 | Gemini WebView (Google only) | `msedgewebview2.exe` | `google.com; *.google.com; googleapis.com; *.googleapis.com; gstatic.com; *.gstatic.com; googleusercontent.com; *.googleusercontent.com; *.google` | 80, 443 | твой прокси |
| 5 | Default | Any | Any | Any | **Direct** |

Правило 4 — для окна входа в аккаунт: приложения Google на Windows рендерят логин через WebView2 (`msedgewebview2.exe`), он общий для многих программ, поэтому ограничиваем его только гуглодоменами.

**Как узнать точные имена exe:** запусти приложение и открой окно Proxifier → вкладка Connections — там видно, какой процесс куда ломится. Если Gemini-приложение называется иначе (например `GeminiApp.exe`) — впиши фактическое имя. То же для Antigravity: должен быть и основной exe, и `language_server.exe`.

## Шаг 3. Заблокировать UDP (против QUIC-утечек)

Proxifier проксирует только TCP — UDP пойдёт напрямую и всё испортит. Блокируем исходящий UDP для конкретных программ брандмауэром. **PowerShell от администратора**, подставь свои пути:

```powershell
New-NetFirewallRule -DisplayName "Antigravity UDP block" -Direction Outbound -Action Block -Protocol UDP -Program "C:\Users\<USER>\AppData\Local\Programs\Antigravity\Antigravity.exe"
New-NetFirewallRule -DisplayName "Antigravity LS UDP block" -Direction Outbound -Action Block -Protocol UDP -Program "C:\Users\<USER>\AppData\Local\Programs\Antigravity\resources\bin\language_server.exe"
New-NetFirewallRule -DisplayName "Gemini UDP block" -Direction Outbound -Action Block -Protocol UDP -Program "C:\Users\<USER>\AppData\Local\Gemini\Gemini.exe"
```

Точные пути смотри в диспетчере задач: правой кнопкой по процессу → «Открыть расположение файла». Пути к `language_server.exe` проверь отдельно — он лежит внутри каталога Antigravity.

Удалить правила, если что: `Remove-NetFirewallRule -DisplayName "Antigravity UDP block"`.

## Шаг 4. Запуск и вход

1. Полностью закрой Gemini и Antigravity (трей → Exit), запусти заново.
2. **Gemini**: войди в Google-аккаунт. Если крутит бесконечную загрузку — смотри правило 4 (WebView) и лог Proxifier.
3. **Antigravity**: при первом входе откроет браузер на OAuth → пройди до конца → вернись в IDE. Модели подтянутся в течение минуты (селектор моделей внизу окна). «No models available» дольше пары минут = что-то не дошло, смотри вкладку Connections в Proxifier.

## Проверка

В окне Proxifier → **Connections**: у процессов `Antigravity.exe` / `language_server.exe` / `Gemini.exe` в колонке Rule должен стоять твой прокси, а не Direct. Красные Failed — смотри, куда ломились.

## Правило переключения VPN ↔ прокси

Как и на macOS: **включил VPN → выключи правила** (File → Proxification Rules → сними галочки, или просто закрой Proxifier и отключи firewall-правила командой `Disable-NetFirewallRule -DisplayName "*UDP block*"`). VPN поверх прокси = двойной слой, Google может зарезать. Выключил VPN → верни всё (`Enable-NetFirewallRule ...`).

## Диагностика

| Симптом | Причина | Лечение |
|---|---|---|
| `locationRejected`, «недоступен для аккаунта» | IP прокси — хостинг/грязный | менять прокси на ISP/residential |
| «No models available» в Antigravity | `language_server.exe` не попал под правило или его UDP не заблокирован | проверить имя exe в Connections, правило брандмауэра |
| Бесконечная загрузка при входе | логин идёт через `msedgewebview2.exe` мимо прокси | правило 4, проверить галочку |
| В Connections всё Direct | правило ниже Default или имя exe не совпало | поднять правило, сверить имя |
| Работает в браузере, не работает в приложении | нормально, приложения проверяются жёстче | добиваться чистого IP |

## Бесплатная альтернатива: ProxiFyre

Если не хочешь платить за Proxifier: **ProxiFyre** (github.com/wiresock/proxifyre) — open source, per-app SOCKS5, умеет и UDP, и DNS-через-прокси (`"dns": {"mode": "Proxy"}` в конфиге). Настройка через `app-config.json`: в `appNames` пишешь `antigravity`, `language_server`, `gemini`, указываешь SOCKS5 с логином/паролем. Минус — GUI минимальный, конфиг руками, пароль хранится в открытом виде в файле.

### TL;DR для своих

Купить ISP-прокси → Proxifier: добавить SOCKS5, включить Resolve through proxy, правила на exe → прокси, Default = Direct → три команды `New-NetFirewallRule` от админа для блокировки UDP → перезапустить приложения. VPN одновременно с правилами не включать.
