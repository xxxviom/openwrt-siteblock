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
