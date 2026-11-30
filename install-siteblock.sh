#!/bin/sh
# Установщик luci-app-siteblock. Запуск на роутере: sh install-siteblock.sh [uninstall]
if [ "$1" = uninstall ]; then
	/etc/init.d/siteblock stop 2>/dev/null
	/etc/init.d/siteblock disable 2>/dev/null
	rm -f /etc/init.d/siteblock /usr/bin/siteblock-apply \
		/usr/share/luci/menu.d/luci-app-siteblock.json \
		/usr/share/rpcd/acl.d/luci-app-siteblock.json
	rm -rf /www/luci-static/resources/view/siteblock
	rm -f /tmp/luci-indexcache* ; rm -rf /tmp/luci-modulecache
	/etc/init.d/rpcd restart
	echo "Удалено (/etc/config/siteblock оставлен)."
	exit 0
fi
set -e
mkdir -p '/etc/config'
if [ ! -f '/etc/config/siteblock' ]; then cat > '/etc/config/siteblock' <<'RBX_EOF'
config main 'main'
	option force_dns '1'
RBX_EOF
fi
mkdir -p '/etc/init.d'
cat > '/etc/init.d/siteblock' <<'RBX_EOF'
#!/bin/sh /etc/rc.common

START=18
USE_PROCD=1

start_service() {
	/usr/bin/siteblock-apply
}

stop_service() {
	/usr/bin/siteblock-apply stop
}

reload_service() {
	/usr/bin/siteblock-apply
}

service_triggers() {
	procd_add_reload_trigger siteblock
}
RBX_EOF
mkdir -p '/usr/bin'
cat > '/usr/bin/siteblock-apply' <<'RBX_EOF'
#!/bin/sh
# siteblock-apply [cron|stop|status]
# Читает /etc/config/siteblock и применяет правила: собственная таблица
# nftables (inet siteblock) + конфиг dnsmasq. Расписание проверяется по cron.

TMPD="${SB_TMPDIR:-/tmp}"
CRONTAB="${SB_CRONTAB:-/etc/crontabs/root}"
. "${SB_FUNCS:-/lib/functions.sh}"

TABLE=siteblock
# каталог конфигов, который реально читает dnsmasq (у новых OpenWrt он свой для каждого экземпляра)
dnsmasq_dir() {
	local d
	d=$(grep -h '^conf-dir=' /var/etc/dnsmasq.conf.* 2>/dev/null | head -n1 | cut -d= -f2 | cut -d, -f1)
	[ -n "$d" ] && echo "$d" || echo "$TMPD/dnsmasq.d"
}
DNSDIR="$(dnsmasq_dir)"
DNSCONF="$DNSDIR/siteblock.conf"
OLDCONF="$TMPD/dnsmasq.d/siteblock.conf"
STATE="$TMPD/siteblock.state"
STAT="$TMPD/siteblock.stat"
W="$TMPD/siteblock.work"
CRONLINE='* * * * * /usr/bin/siteblock-apply cron'

# публичные DNS-серверы, через которые устройства обходят роутер (DoH/DoT/DoH3)
DOH4="8.8.8.8, 8.8.4.4, 1.1.1.1, 1.0.0.1, 9.9.9.9, 149.112.112.112, 208.67.222.222, 208.67.220.220, 94.140.14.14, 94.140.15.15, 76.76.2.0, 76.76.10.0"
DOH6="2001:4860:4860::8888, 2001:4860:4860::8844, 2606:4700:4700::1111, 2606:4700:4700::1001, 2620:fe::fe, 2620:fe::9, 2a10:50c0::ad1:ff, 2a10:50c0::ad2:ff"
DOH_HOSTS="dns.google dns.google.com cloudflare-dns.com mozilla.cloudflare-dns.com chrome.cloudflare-dns.com one.one.one.one dns.quad9.net dns9.quad9.net dns10.quad9.net dns11.quad9.net doh.opendns.com dns.adguard.com dns.adguard-dns.com dns.nextdns.io doh.cleanbrowsing.org doh.dns.sb"

sni_supported() { command -v iptables >/dev/null 2>&1 && iptables -m string --help >/dev/null 2>&1; }

ipt_clear() {
	local t
	for t in iptables ip6tables; do
		command -v $t >/dev/null 2>&1 || continue
		$t -D FORWARD -j SITEBLOCK 2>/dev/null
		$t -F SITEBLOCK 2>/dev/null
		$t -X SITEBLOCK 2>/dev/null
	done
}

nftset_supported() { dnsmasq --version 2>/dev/null | grep -qw nftset; }
restart_dnsmasq() { pidof dnsmasq >/dev/null && /etc/init.d/dnsmasq restart >/dev/null 2>&1; }

cron_ctl() {
	mkdir -p "$(dirname "$CRONTAB")"; touch "$CRONTAB"
	grep -v 'siteblock-apply' "$CRONTAB" > "$CRONTAB.sb" 2>/dev/null
	[ "$1" = on ] && echo "$CRONLINE" >> "$CRONTAB.sb"
	if cmp -s "$CRONTAB" "$CRONTAB.sb"; then rm -f "$CRONTAB.sb"; else mv "$CRONTAB.sb" "$CRONTAB"; fi
	if [ "$1" = on ]; then pidof crond >/dev/null || /etc/init.d/cron restart >/dev/null 2>&1; fi
}

clear_rules() {
	if [ -f "$DNSCONF" ] || [ -f "$OLDCONF" ]; then rm -f "$DNSCONF" "$OLDCONF"; restart_dnsmasq; fi
	nft delete table inet $TABLE 2>/dev/null
	ipt_clear
	rm -f "$STATE"
}

case "$1" in
	stop)
		clear_rules; cron_ctl off
		printf 'act=0\ntot=0\n' > "$STAT"
		exit 0 ;;
	status)
		act=0; tot=0; [ -f "$STAT" ] && . "$STAT"
		if nftset_supported; then n="да"; else n="нет (нужен dnsmasq-full)"; fi
		if sni_supported; then q="да"; else q="нет (apk add kmod-ipt-filter iptables-mod-filter)"; fi
		echo "Активных правил сейчас: $act из $tot. Блокировка доменов у отдельных устройств: $n. Блокировка по имени в TLS (SNI): $q"
		exit 0 ;;
esac

# ---------- время ----------
now=$(date +%H:%M)
today=$(date +%a | tr 'A-Z' 'a-z')
yday=$(date -d "@$(( $(date +%s) - 86400 ))" +%a 2>/dev/null | tr 'A-Z' 'a-z')

to_min() {
	local h="${1%%:*}" m="${1##*:}"
	h="${h#0}"; m="${m#0}"
	echo $(( ${h:-0} * 60 + ${m:-0} ))
}
now_m=$(to_min "$now")

day_ok() {
	[ -z "$1" ] && return 0
	case " $1 " in *" $2 "*) return 0 ;; esac
	return 1
}

in_schedule() {
	local st="$1" sp="$2" wd="$3" a b
	[ -z "$st$sp$wd" ] && return 0
	if [ -z "$st" ] || [ -z "$sp" ]; then day_ok "$wd" "$today"; return; fi
	a=$(to_min "$st"); b=$(to_min "$sp")
	if [ "$a" -eq "$b" ]; then day_ok "$wd" "$today"; return; fi
	if [ "$a" -lt "$b" ]; then
		[ "$now_m" -ge "$a" ] && [ "$now_m" -lt "$b" ] && day_ok "$wd" "$today"
	else
		{ [ "$now_m" -ge "$a" ] && day_ok "$wd" "$today"; } || { [ "$now_m" -lt "$b" ] && day_ok "$wd" "$yday"; }
	fi
}

# ---------- правила ----------
handle_rule() {
	local sid="$1" enabled all macs domains nets st sp wd m d n ml nl k sni
	total=$((total + 1))
	config_get_bool enabled "$sid" enabled 1
	[ "$enabled" = 1 ] || return 0
	config_get_bool all "$sid" all 1
	config_get macs "$sid" mac ""
	config_get domains "$sid" domain ""
	config_get nets "$sid" ip4 ""
	config_get st "$sid" start_time ""
	config_get sp "$sid" stop_time ""
	config_get wd "$sid" weekdays ""
	[ -n "$st$sp$wd" ] && has_sched=1
	in_schedule "$st" "$sp" "$wd" || return 0

	if [ "$all" = 1 ]; then
		scope=""; any_all=1
	else
		[ -n "$macs" ] || return 0
		ml=""
		for m in $macs; do
			m=$(echo "$m" | tr 'A-Z' 'a-z')
			ml="${ml:+$ml, }$m"
			echo "$m" >> "$W/macs"
		done
		scope="ether saddr { $ml }"
	fi

	config_get sni "$sid" sni ""
	for k in $sni; do
		case "$k" in ""|-*|*[!A-Za-z0-9._-]*) continue ;; esac
		if [ "$all" = 1 ]; then
			echo "all $k" >> "$W/sni"
		else
			for m in $macs; do echo "$(echo "$m" | tr 'A-Z' 'a-z') $k" >> "$W/sni"; done
		fi
	done

	if [ -n "$nets" ]; then
		nl=""
		for n in $nets; do nl="${nl:+$nl, }$n"; done
		echo "	set n_$sid { type ipv4_addr; flags interval; auto-merge; elements = { $nl }; }" >> "$W/sets"
		echo "		$scope ip daddr @n_$sid reject" >> "$W/chain"
	fi

	if [ -n "$domains" ]; then
		if [ "$all" = 1 ]; then
			for d in $domains; do echo "address=/$d/" >> "$W/dns"; done
		elif [ "$nfs" = 1 ]; then
			echo "	set d4_$sid { type ipv4_addr; flags timeout; }" >> "$W/sets"
			echo "	set d6_$sid { type ipv6_addr; flags timeout; }" >> "$W/sets"
			echo "		$scope ip daddr @d4_$sid reject" >> "$W/chain"
			echo "		$scope ip6 daddr @d6_$sid reject" >> "$W/chain"
			for d in $domains; do
				echo "nftset=/$d/4#inet#$TABLE#d4_$sid,6#inet#$TABLE#d6_$sid" >> "$W/dns"
			done
		fi
	fi
	active=$((active + 1))
}

rm -rf "$W"; mkdir -p "$W"
: > "$W/sets"; : > "$W/chain"; : > "$W/dns"; : > "$W/macs"; : > "$W/sni"
total=0; active=0; any_all=0; has_sched=0
nfs=0; nftset_supported && nfs=1

config_load siteblock
config_get_bool force_dns main force_dns 1
config_get_bool block_doh main block_doh 1
config_foreach handle_rule rule

if [ "$has_sched" = 1 ]; then cron_ctl on; else cron_ctl off; fi
printf 'act=%s\ntot=%s\n' "$active" "$total" > "$STAT"

if [ "$active" -eq 0 ]; then
	clear_rules; rm -rf "$W"; exit 0
fi

if [ "$block_doh" = 1 ] && [ "$any_all" -eq 1 ]; then
	for d in $DOH_HOSTS; do echo "address=/$d/" >> "$W/dns"; done
fi

if [ "$any_all" -eq 1 ]; then fscope=""; else fscope="ether saddr { $(sort -u "$W/macs" | tr '\n' ',' | sed 's/,$//; s/,/, /g') }"; fi
macs_u=$(sort -u "$W/macs" | tr '\n' ',' | sed 's/,$//; s/,/, /g')
{
	echo "table inet $TABLE {"
	cat "$W/sets"
	echo "	chain sb_fwd {"
	echo "		type filter hook forward priority -5; policy accept;"
	cat "$W/chain"
	if [ "$force_dns" = 1 ]; then
		echo "		$fscope tcp dport 853 reject"
	fi
	if [ "$block_doh" = 1 ]; then
		echo "		$fscope ip daddr { $DOH4 } meta l4proto { tcp, udp } th dport { 443, 853 } reject"
		echo "		$fscope ip6 daddr { $DOH6 } meta l4proto { tcp, udp } th dport { 443, 853 } reject"
	fi
	echo "	}"
	if [ "$force_dns" = 1 ]; then
		lan_if="$(uci -q get network.lan.device)"; [ -n "$lan_if" ] || lan_if=br-lan
		echo "	chain sb_dnsredir {"
		echo "		type nat hook prerouting priority -105; policy accept;"
		echo "		$fscope iifname \"$lan_if\" udp dport 53 redirect to :53"
		echo "		$fscope iifname \"$lan_if\" tcp dport 53 redirect to :53"
		echo "	}"
	fi
	echo "}"
} > "$W/nft"

new=$(cat "$W/nft" "$W/dns" "$W/sni" | md5sum | cut -d' ' -f1)
if [ "$1" = cron ] && [ "$new" = "$(cat "$STATE" 2>/dev/null)" ] && nft list table inet $TABLE >/dev/null 2>&1 \
	&& { [ ! -s "$W/sni" ] || iptables -S SITEBLOCK >/dev/null 2>&1; }; then
	rm -rf "$W"; exit 0
fi

nft delete table inet $TABLE 2>/dev/null
if ! nft -f "$W/nft"; then
	echo "siteblock: не удалось загрузить правила nftables" >&2
	exit 1
fi

old_dns=$(cat "$DNSCONF" 2>/dev/null)
new_dns=$(cat "$W/dns")
if [ "$old_dns" != "$new_dns" ]; then
	mkdir -p "$DNSDIR"
	[ "$OLDCONF" != "$DNSCONF" ] && rm -f "$OLDCONF"
	if [ -n "$new_dns" ]; then cp "$W/dns" "$DNSCONF"; else rm -f "$DNSCONF"; fi
	restart_dnsmasq
fi
ipt_clear
if [ -s "$W/sni" ]; then
	if sni_supported; then
		for t in iptables ip6tables; do
			command -v $t >/dev/null 2>&1 || continue
			$t -N SITEBLOCK 2>/dev/null
			$t -I FORWARD 1 -j SITEBLOCK
			while read -r who kw; do
				if [ "$who" = all ]; then
					$t -A SITEBLOCK -p tcp --dport 443 -m string --algo bm --string "$kw" -j REJECT --reject-with tcp-reset
				else
					$t -A SITEBLOCK -p tcp --dport 443 -m mac --mac-source "$who" -m string --algo bm --string "$kw" -j REJECT --reject-with tcp-reset 2>/dev/null \
						|| echo "siteblock: для устройства $who нужен модуль mac (apk add kmod-ipt-extra iptables-mod-extra)" >&2
				fi
			done < "$W/sni"
		done
	else
		echo "siteblock: блокировка по SNI недоступна (apk add kmod-ipt-filter iptables-mod-filter)" >&2
	fi
fi
echo "$new" > "$STATE"
rm -rf "$W"
exit 0
RBX_EOF
mkdir -p '/usr/share/luci/menu.d'
cat > '/usr/share/luci/menu.d/luci-app-siteblock.json' <<'RBX_EOF'
{
	"admin/network/siteblock": {
		"title": "Блокировка сайтов",
		"order": 60,
		"action": {
			"type": "view",
			"path": "siteblock/settings"
		},
		"depends": {
			"acl": [ "luci-app-siteblock" ],
			"uci": { "siteblock": true }
		}
	}
}
RBX_EOF
mkdir -p '/usr/share/rpcd/acl.d'
cat > '/usr/share/rpcd/acl.d/luci-app-siteblock.json' <<'RBX_EOF'
{
	"luci-app-siteblock": {
		"description": "Grant access to site blocker settings",
		"read": {
			"uci": [ "siteblock" ],
			"file": {
				"/usr/bin/siteblock-apply": [ "exec" ]
			},
			"ubus": {
				"luci-rpc": [ "getHostHints" ]
			}
		},
		"write": {
			"uci": [ "siteblock" ]
		}
	}
}
RBX_EOF
mkdir -p '/www/luci-static/resources/view/siteblock'
cat > '/www/luci-static/resources/view/siteblock/settings.js' <<'RBX_EOF'
'use strict';
'require view';
'require form';
'require fs';
'require rpc';
'require ui';
'require uci';

var callHostHints = rpc.declare({
	object: 'luci-rpc',
	method: 'getHostHints',
	expect: { '': {} }
});

/* Готовые шаблоны. Чтобы добавить свой — допишите строку сюда
   или создайте правило «со своим списком» прямо в интерфейсе. */
var PRESETS = [
	{ id: 'youtube',   name: 'YouTube',   domains: [ 'youtube.com', 'youtu.be', 'googlevideo.com', 'ytimg.com', 'youtube-nocookie.com', 'youtubei.googleapis.com' ] },
	{ id: 'roblox',    name: 'Roblox',    domains: [ 'roblox.com', 'rbxcdn.com', 'rbx.com', 'robloxlabs.com' ], ip4: [ '128.116.0.0/16' ] },
	{ id: 'tiktok',    name: 'TikTok',    sni: [ 'tiktokcdn', 'tiktokv', 'tiktok.com', 'byteoversea', 'ibytedtos', 'muscdn.com' ], domains: [ 'tiktok.com', 'tiktokv.com', 'tiktokcdn.com', 'tiktokcdn-us.com', 'byteoversea.com', 'ibytedtos.com', 'muscdn.com' ] },
	{ id: 'instagram', name: 'Instagram', domains: [ 'instagram.com', 'cdninstagram.com' ] },
	{ id: 'facebook',  name: 'Facebook',  domains: [ 'facebook.com', 'fbcdn.net', 'fb.com', 'messenger.com' ] },
	{ id: 'discord',   name: 'Discord',   domains: [ 'discord.com', 'discord.gg', 'discordapp.com', 'discordapp.net', 'discord.media' ] },
	{ id: 'telegram',  name: 'Telegram',  domains: [ 'telegram.org', 't.me', 'telegram.me', 'telegra.ph', 'cdn-telegram.org' ] },
	{ id: 'twitch',    name: 'Twitch',    domains: [ 'twitch.tv', 'ttvnw.net', 'jtvnw.net', 'twitchcdn.net' ] },
	{ id: 'netflix',   name: 'Netflix',   domains: [ 'netflix.com', 'nflxvideo.net', 'nflximg.net', 'nflxext.com', 'nflxso.net' ] },
	{ id: 'steam',     name: 'Steam',     domains: [ 'steampowered.com', 'steamcommunity.com', 'steamstatic.com', 'steamcontent.com' ] },
	{ id: 'epic',      name: 'Fortnite / Epic Games', domains: [ 'epicgames.com', 'fortnite.com', 'unrealengine.com' ] },
	{ id: 'minecraft', name: 'Minecraft', domains: [ 'minecraft.net', 'mojang.com', 'minecraftservices.com' ] },
	{ id: 'x',         name: 'X (Twitter)', domains: [ 'twitter.com', 'x.com', 'twimg.com', 't.co' ] },
	{ id: 'reddit',    name: 'Reddit',    domains: [ 'reddit.com', 'redd.it', 'redditstatic.com', 'redditmedia.com' ] },
	{ id: 'snapchat',  name: 'Snapchat',  domains: [ 'snapchat.com', 'sc-cdn.net' ] }
];

var DAYS = [ [ 'mon', 'Пн' ], [ 'tue', 'Вт' ], [ 'wed', 'Ср' ], [ 'thu', 'Чт' ], [ 'fri', 'Пт' ], [ 'sat', 'Сб' ], [ 'sun', 'Вс' ] ];

function validTime(section_id, value) {
	if (value === '' || /^([01]?\d|2[0-3]):[0-5]\d$/.test(value))
		return true;
	return _('Формат ЧЧ:ММ, например 08:00');
}

return view.extend({
	load: function() {
		return Promise.all([
			callHostHints().catch(function() { return {}; }),
			fs.exec_direct('/usr/bin/siteblock-apply', [ 'status' ]).catch(function() { return ''; })
		]);
	},

	render: function(data) {
		var hints = data[0] || {};
		var status = String(data[1] || '').trim();
		var m, s, o;

		m = new form.Map('siteblock', _('Блокировка сайтов и сервисов'),
			_('Выберите сервис в списке и нажмите «Добавить». Затем включите правило, нажмите «Сохранить и применить» — готово. ' +
			  'Правило можно ограничить отдельными устройствами и временем (кнопка «Изменить»).'));

		/* ---- список правил ---- */
		s = m.section(form.GridSection, 'rule');
		s.anonymous = true;
		s.addremove = true;
		s.sortable = false;
		s.nodescriptions = true;
		s.modaltitle = _('Правило блокировки');

		s.renderSectionAdd = function() {
			var self = this;
			var sel = E('select', { 'class': 'cbi-input-select', 'style': 'margin-right:.6em' },
				[ E('option', { value: '' }, _('— свой список сайтов —')) ].concat(
					PRESETS.map(function(p) { return E('option', { value: p.id }, p.name); })));

			var btn = E('button', {
				'class': 'cbi-button cbi-button-add',
				'click': ui.createHandlerFn(this, function() {
					var p = PRESETS.filter(function(x) { return x.id === sel.value; })[0];
					var cfg = self.uciconfig || self.map.config;
					var sid = self.map.data.add(cfg, 'rule', null);
					self.map.data.set(cfg, sid, 'label', p ? p.name : _('Новое правило'));
					self.map.data.set(cfg, sid, 'enabled', '1');
					self.map.data.set(cfg, sid, 'all', '1');
					if (p && p.domains) self.map.data.set(cfg, sid, 'domain', p.domains.slice());
					if (p && p.ip4) self.map.data.set(cfg, sid, 'ip4', p.ip4.slice());
					if (p) {
						var sni = p.sni || (p.domains || []).filter(function(d) { return d.length >= 9; });
						if (sni.length) self.map.data.set(cfg, sid, 'sni', sni.slice());
					}
					return self.map.save(null, true);
				})
			}, _('Добавить'));

			return E('div', { 'class': 'cbi-section-create' }, [ sel, btn ]);
		};

		o = s.option(form.DummyValue, '_title', _('Название'));
		o.tableonly = true;
		o.render = function() { return E('div', { 'style': 'display:none' }); };
		o.textvalue = function(sid) {
			var l = uci.get('siteblock', sid, 'label');
			var d = uci.get('siteblock', sid, 'domain') || [];
			if (!Array.isArray(d)) d = String(d).split(/\s+/);
			var hit = PRESETS.filter(function(p) { return d.indexOf(p.domains[0]) >= 0; })[0];
			var title = l || (hit ? hit.name : (d[0] || _('Без названия')));
			return E('span', { 'style': 'font-size:1.4em;font-weight:700;line-height:1.3' }, title);
		};

		o = s.option(form.Value, 'label', _('Своё название (необязательно)'));
		o.optional = true;
		o.modalonly = true;

		o = s.option(form.DummyValue, '_sites', _('Сайты'));
		o.tableonly = true;
		o.render = function() { return E('div', { 'style': 'display:none' }); };
		o.rawhtml = false;
		o.textvalue = function(sid) {
			var d = uci.get('siteblock', sid, 'domain') || [];
			if (!Array.isArray(d)) d = String(d).split(/\s+/);
			d = d.filter(function(x) { return x; });
			return d.length ? d.slice(0, 3).join(', ') + (d.length > 3 ? ' …' : '') : '—';
		};

		o = s.option(form.Flag, 'enabled', _('Блокировать'));
		o.default = '1';
		o.rmempty = false;
		o.editable = true;

		o = s.option(form.Flag, 'all', _('Все устройства'));
		o.default = '1';
		o.rmempty = false;
		o.editable = true;

		o = s.option(form.DynamicList, 'mac', _('Только эти устройства'),
			_('Правило действует только на выбранные устройства.'));
		o.modalonly = true;
		o.datatype = 'macaddr';
		o.depends('all', '0');
		Object.keys(hints).forEach(function(mac) {
			var name = hints[mac] && hints[mac].name;
			o.value(mac, name ? '%s (%s)'.format(mac, name) : mac);
		});

		o = s.option(form.DynamicList, 'domain', _('Домены'),
			_('Поддомены блокируются автоматически. Можно добавлять любые сайты.'));
		o.modalonly = true;
		o.datatype = 'hostname';
		o.placeholder = 'example.com';

		o = s.option(form.DynamicList, 'ip4', _('IP-сети (необязательно)'),
			_('Для сервисов, которые подключаются напрямую по IP (например, игровые серверы).'));
		o.modalonly = true;
		o.datatype = 'cidr4';

		o = s.option(form.DynamicList, 'sni', _('Имена в TLS (SNI)'),
			_('Блокирует соединения, в которых приложение называет такое имя сервера, даже если оно подключается по готовому IP-адресу. ' +
			  'Нужны пакеты kmod-ipt-filter и iptables-mod-filter. Не добавляйте короткие слова: они могут совпасть с посторонними сайтами.'));
		o.modalonly = true;
		o.placeholder = 'tiktokcdn';
		o.validate = function(section_id, value) {
			return (value === '' || /^[A-Za-z0-9._-]+$/.test(value)) ? true : _('Только буквы, цифры, точка, дефис, подчёркивание');
		};

		o = s.option(form.Value, 'start_time', _('Блокировать с'),
			_('Необязательно. Пусто — круглосуточно.'));
		o.modalonly = true;
		o.placeholder = '08:00';
		o.validate = validTime;

		o = s.option(form.Value, 'stop_time', _('Блокировать до'));
		o.modalonly = true;
		o.placeholder = '20:00';
		o.validate = validTime;

		o = s.option(form.MultiValue, 'weekdays', _('Дни недели'),
			_('Пусто — каждый день.'));
		o.modalonly = true;
		o.display_size = 7;
		DAYS.forEach(function(d) { o.value(d[0], _(d[1])); });

		/* ---- общие настройки ---- */
		s = m.section(form.NamedSection, 'main', 'main', _('Общие настройки'));
		s.addremove = false;

		o = s.option(form.Flag, 'force_dns', _('Запретить обход через свой DNS'),
			_('DNS-запросы устройств перенаправляются на роутер, DNS-over-TLS блокируется. Без этого блокировку обходит смена DNS на устройстве.'));
		o.default = '1';
		o.rmempty = false;

		o = s.option(form.Flag, 'block_doh', _('Блокировать публичные DNS-серверы'),
			_('Закрывает обход через DNS-over-HTTPS и «Частный DNS» (Google, Cloudflare, Quad9, AdGuard и др.). Рекомендуется держать включённым.'));
		o.default = '1';
		o.rmempty = false;

		o = s.option(form.DummyValue, '_status', _('Состояние'));
		o.cfgvalue = function() { return status || '—'; };

		return m.render();
	}
});
RBX_EOF
chmod +x /usr/bin/siteblock-apply /etc/init.d/siteblock
/etc/init.d/siteblock enable
/etc/init.d/siteblock start
rm -f /tmp/luci-indexcache* ; rm -rf /tmp/luci-modulecache
/etc/init.d/rpcd restart
echo "Готово: LuCI → Network → Блокировка сайтов"
siteblock-apply status || true
dnsmasq --version 2>/dev/null | grep -qw nftset || echo "Примечание: для блокировки доменов у отдельных устройств нужен dnsmasq-full. Для правил «все устройства» не нужен."
