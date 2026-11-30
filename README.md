# luci-app-siteblock

Универсальный блокировщик сайтов и сервисов для OpenWrt с интерфейсом в LuCI
(Network → Блокировка сайтов).

- готовые шаблоны: YouTube, Roblox, TikTok, Instagram, Facebook, Discord, Telegram, Twitch, Netflix, Steam, Fortnite, Minecraft, X, Reddit, Snapchat; любые свои домены
- на все устройства или только на выбранные (по MAC)
- расписание: время и дни недели
- защита от обхода через сторонний DNS (перенаправление :53, блокировка DoT :853)
- отдельная таблица nftables `inet siteblock`, конфиг firewall не затрагивается

## Установка с компьютера

Копировать файл на роутер вручную не нужно: установщик передаётся по SSH одной командой.
Нужен SSH-доступ к роутеру под `root` (на OpenWrt он включён по умолчанию).

1. Скачайте [`install-siteblock.sh`](install-siteblock.sh) в любую папку.
2. Откройте терминал в этой папке и выполните (замените `192.168.1.1` на адрес вашего роутера).

**Windows** — в `cmd`, не в PowerShell (в PowerShell оператор `<` не работает):

```
ssh root@192.168.1.1 "tr -d '\r' > /tmp/i.sh && sh /tmp/i.sh; rm -f /tmp/i.sh" < install-siteblock.sh
```

**Linux / macOS:**

```sh
ssh root@192.168.1.1 "tr -d '\r' > /tmp/i.sh && sh /tmp/i.sh; rm -f /tmp/i.sh" < install-siteblock.sh
```

`tr -d '\r'` убирает символы конца строки Windows (CRLF), иначе скрипт может не запуститься.
В конце появится строка «Готово: LuCI → Network → Блокировка сайтов».

3. Откройте LuCI и обновите страницу (Ctrl+F5): **Network → Блокировка сайтов**.
4. Выберите сервис в списке → **Добавить** → проверьте тумблеры → **Сохранить и применить**.

Если пункта нет в меню, выполните на роутере `rm -rf /tmp/luci-*; /etc/init.d/rpcd restart` и обновите страницу.

### Установка прямо с GitHub (репозиторий публичный, на роутере есть HTTPS)

```sh
ssh root@192.168.1.1 "wget -qO /tmp/i.sh https://raw.githubusercontent.com/xxxviom/openwrt-siteblock/main/install-siteblock.sh && sh /tmp/i.sh; rm -f /tmp/i.sh"
```

### Обновление

Повторите ту же команду с новым `install-siteblock.sh`. Ваши правила сохраняются.

### Удаление

Та же команда, но `sh /tmp/i.sh uninstall` вместо `sh /tmp/i.sh`. Настройки остаются в `/etc/config/siteblock`.

### Проверка

- `siteblock-apply status` на роутере — сколько правил активно;
- `nft list table inet siteblock` — загруженные правила;
- с устройства откройте заблокированный сайт — он не должен загружаться.

## Блокировка по имени сервера (SNI)

Некоторые приложения (например, TikTok) подключаются к серверам по готовым IP-адресам и обходят DNS.
Для них у каждого правила есть поле **«Имена в TLS (SNI)»**: соединения, в которых приложение называет такое имя
сервера, разрываются независимо от IP. Нужны пакеты:

```sh
apk add kmod-ipt-filter iptables-mod-filter        # OpenWrt 25.x (apk)
# opkg install kmod-ipt-filter iptables-mod-filter  # старые версии (opkg)
```

Для правил «только выбранные устройства» дополнительно нужен модуль `mac` (`kmod-ipt-extra`, `iptables-mod-extra`).
Для IPv6 нужен `ip6tables-nft`. Не добавляйте в это поле короткие слова: они могут совпасть с посторонними сайтами.

## Ограничения

- Блокировка доменов только для выбранных устройств требует `dnsmasq-full` (nftset).
- DoH в браузере, VPN и мобильный интернет обходят блокировку на уровне роутера.
- Списки доменов в шаблонах составлены вручную и могут быть неполными.
