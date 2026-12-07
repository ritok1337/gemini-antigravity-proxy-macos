# Gemini и Antigravity на macOS через прокси (без VPN)

Рабочая схема: приложения **Gemini** и **Antigravity IDE** пускают трафик через отдельный прокси с помощью **ProxyBridge**, остальная система ходит напрямую. VPN не нужен.

Проверено: macOS, ProxyBridge, Gemini.app, Antigravity v2.38.0. Декабрь 2026.

---

## Почему не просто VPN / прокси в браузере

- Google режет вход в **нативных** приложениях (Gemini.app, Antigravity) по репутации IP жёстче, чем в браузере. Ошибка `locationRejected` / «Gemini недоступен для этого аккаунта» — это IP прокси в чёрном списке, а не аккаунт.
- Приложения лезут через QUIC (UDP) — часть трафика идёт мимо прокси, и Google видит твой реальный российский IP. Поэтому UDP надо блокировать.
- Раз UDP заблокирован, у приложений ломается DNS — поэтому домены прописываем в `/etc/hosts`.

## Что понадобится

1. **Прокси с «чистым» IP.** Критично:
   - Тип: **статический ISP / residential** (не хостинг, не датацентр).
   - Проверка IP перед покупкой/после: `curl "http://proxycheck.io/v2/<IP>?vpn=3&asn=1&risk=1"` — нужно `risk` близко к 0, `type: Business/ISP`, `proxy/vpn: no`.
   - Хостинговые IP (PQ.Hosting и т.п.) подходят для браузера, но Google у них режет вход в приложения. Провал: риск 66. Успех: AS3257 GTT, риск 0.
   - Рабочий вариант: proxys.world (proxys.io), тариф «Статические ISP». Формат: `IP:PORT:ЛОГИН:ПАРОЛЬ`, протокол SOCKS5 (HTTP на том же порту может не работать — проверяй оба).
   - Если купил и IP мусорный — у многих есть манибек 24 часа.
2. **ProxyBridge** (перехватчик трафика per-app на macOS).
3. Приложения Gemini и Antigravity.

## Шаг 1. Добавить прокси в ProxyBridge

1. ProxyBridge → меню **Proxy → Proxy Settings**.
2. Добавь прокси: тип **SOCKS5**, хост, порт, логин, пароль.
3. Назначь его **Default** (прокси по умолчанию) — правила ниже ссылаются на DEFAULT.
4. Проверка прокси из терминала (подставь свои данные):
   ```bash
   curl -x socks5h://ЛОГИН:ПАРОЛЬ@IP:ПОРТ https://ipinfo.io/ip
   ```
   Должен вернуться IP прокси.

## Шаг 2. Импортировать правила

Файл `ProxyBridge-Rules.json` (рядом с этой инструкцией) импортируй:
ProxyBridge → **Import** → выбрать файл. Должно появиться 6 правил, все включены:

| # | Правило | Что делает |
|---|---------|-----------|
| 1 | Antigravity IDE via proxy | весь TCP Antigravity + language_server → прокси |
| 2 | Antigravity UDP block | блок UDP (убивает QUIC-утечки) |
| 3 | Gemini app via proxy | весь TCP Gemini.app → прокси |
| 4 | Gemini UDP block | блок UDP |
| 5 | Gemini WebView via proxy (Google only) | WebKit-процесс (окно логина) → прокси, только гуглодомены, порты 80;443 |
| 6 | Gemini WebView UDP block | блок UDP для WebKit |

Если импортируешь руками — смотри точные строки процессов в JSON, там есть подводные камни (`language_server` для Antigravity, `agy` для Gemini).

## Шаг 3. /etc/hosts (фикс DNS)

UDP заблокирован → обычный DNS у этих приложений мёртв. Прописываем IP доменов Google:

```bash
sudo sh -c 'cat >> /etc/hosts << "EOF"

# --- Google apps via proxy (DNS fix) ---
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
EOF'
```

Перед изменением сделай бэкап: `sudo cp /etc/hosts /etc/hosts.bak`.

Если что-то из Google вдруг перестанет открываться — IP могли устареть, обнови через DoH:
```bash
curl -s "https://1.1.1.1/dns-query?name=ДОМЕН&type=A" -H 'accept: application/dns-json'
```

## Шаг 4. Запуск и вход

1. Полностью закрой Gemini и Antigravity (Cmd+Q), запусти заново.
2. **Gemini**: пройди вход в Google-аккаунт. Окно логина — WebKit, его гуглотрафик тоже идёт через прокси (правило 5).
3. **Antigravity**: при первом входе кинет в браузер на OAuth — пройди до конца, вернись в IDE. Модели подтянутся через минуту (смотри селектор моделей внизу).

## Правило переключения VPN ↔ прокси

Если иногда пользуешься VPN (incy и т.п.):

- **Включил VPN** → сними галочки со всех правил в ProxyBridge (иначе трафик пойдёт через прокси поверх VPN, и Google может зарезать).
- **Выключил VPN** → верни галочки.

## Диагностика

| Симптом | Причина | Лечение |
|---|---|---|
| `locationRejected` / «недоступен для аккаунта» в Gemini | IP прокси в чёрном списке Google (хостинг) | менять прокси на ISP/residential, risk→0 |
| «No models available», `context deadline exceeded` в Antigravity | не резолвятся `generativelanguage.googleapis.com` / `daily-cloudcode-pa.googleapis.com` | шаг 3 (hosts) |
| Бесконечная загрузка при входе | UDP-утечка или правило WebKit выключено | проверить галочки правил 5–6 |
| Работает в браузере, но не в приложении | нормально: приложение проверяется жёстче | добиваться чистого IP |
| Вообще ничего не идёт через прокси | опечатка в порте (1000 vs 10000), мёртвый прокси | тест curl-ом из шага 1 |

Смотреть, кто куда ходит: ProxyBridge → окно лога, фильтр по имени процесса (`language_server`, `Gemini`, `Antigravity`).

---

### TL;DR для своих

Купить статический ISP-прокси (не хостинг!), добавить в ProxyBridge как Default, импортировать `ProxyBridge-Rules.json`, выполнить команду из шага 3, перезапустить приложения. VPN при включённых правилах не включать.
