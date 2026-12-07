# Gemini + Antigravity на macOS через прокси (без VPN)

Точечное проксирование приложений Google (Gemini.app, Antigravity IDE) на macOS
через ProxyBridge — система ходит напрямую, VPN не нужен.

## Файлы

- **`Google-Gemini-Antigravity-через-прокси-инструкция.md`** — пошаговая инструкция для **macOS**: покупка правильного прокси, настройка ProxyBridge, /etc/hosts, диагностика.
- **`Windows-Gemini-Antigravity-через-прокси-инструкция.md`** — то же самое для **Windows**: Proxifier вместо ProxyBridge, блокировка UDP через брандмауэр.
- **`ProxyBridge-Rules.json`** — готовые 6 правил, импортируются в ProxyBridge одной кнопкой (Import).
- **`agent-runbook-google-proxy-setup.md`** — runbook для AI-агента: дай его агенту (Kimi/Claude/др.) вместе с JSON правил, и он повторит настройку автономно.

## TL;DR

1. Купить **статический ISP-прокси** (не хостинг!) — проверка: `curl "http://proxycheck.io/v2/<IP>?vpn=3&asn=1&risk=1"`, нужен risk ≈ 0.
2. Добавить его в ProxyBridge → Proxy Settings, назначить Default.
3. Import → `ProxyBridge-Rules.json` (6 правил, все включены).
4. Прописать домены Google в `/etc/hosts` (команда в инструкции, шаг 3).
5. Перезапустить Gemini и Antigravity.

Проверено: декабрь 2026, Antigravity v2.38.0, Gemini.app.
