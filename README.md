# luci-app-siteblock

Универсальный блокировщик сайтов и сервисов для OpenWrt с интерфейсом в LuCI
(Network → Блокировка сайтов).

- готовые шаблоны: YouTube, Roblox, TikTok, Instagram, Facebook, Discord, Telegram, Twitch, Netflix, Steam, Fortnite, Minecraft, X, Reddit, Snapchat; любые свои домены
- на все устройства или только на выбранные (по MAC)
- расписание: время и дни недели
- защита от обхода через сторонний DNS (перенаправление :53, блокировка DoT :853)
- отдельная таблица nftables `inet siteblock`, конфиг firewall не затрагивается

## Установка

```sh
scp install-siteblock.sh root@192.168.1.1:/tmp/
ssh root@192.168.1.1 sh /tmp/install-siteblock.sh
```

Удаление: `sh install-siteblock.sh uninstall`.

`install-siteblock.sh` собирается из каталога `root/` (все файлы встроены в один скрипт).

## Ограничения

- Блокировка доменов только для выбранных устройств требует `dnsmasq-full` (nftset).
- DoH в браузере, VPN и мобильный интернет обходят блокировку на уровне роутера.
- Списки доменов в шаблонах составлены вручную и могут быть неполными.
