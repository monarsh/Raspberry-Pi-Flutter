'use strict';
'require view';
'require form';
'require poll';
'require rpc';
'require ui';

var callStatus = rpc.declare({ object: 'luci.netbird', method: 'status' });
var callConnect = rpc.declare({ object: 'luci.netbird', method: 'connect' });
var callDisconnect = rpc.declare({ object: 'luci.netbird', method: 'disconnect' });
var callLogout = rpc.declare({ object: 'luci.netbird', method: 'logout' });

var POLL_SECONDS = 5;

/* Text goes into arrays, because E() reads a plain string as HTML. */
function row(label, value) {
	return E('tr', { 'class': 'tr' }, [
		E('td', { 'class': 'td left', 'width': '33%' }, [ label ]),
		E('td', { 'class': 'td left' }, Array.isArray(value) ? value : [ value || '-' ])
	]);
}

function link(state) {
	if (!state)
		return '-';

	return state.connected ? _('Connected') : (state.error || _('Disconnected'));
}

function peerState(peer) {
	if (peer.status != 'Connected')
		return peer.status;

	return '%s (%s)'.format(peer.status, peer.connectionType == 'Relayed' ? _('relayed') : _('direct'));
}

function renderPeers(peers) {
	var table = E('table', { 'class': 'table' }, [
		E('tr', { 'class': 'tr table-titles' }, [
			E('th', { 'class': 'th' }, [ _('Peer') ]),
			E('th', { 'class': 'th' }, [ _('NetBird IP') ]),
			E('th', { 'class': 'th' }, [ _('Status') ]),
			E('th', { 'class': 'th' }, [ _('Latency') ]),
			E('th', { 'class': 'th' }, [ _('Received / Sent') ]),
			E('th', { 'class': 'th' }, [ _('Networks') ])
		])
	]);

	cbi_update_table(table, peers.map(function(peer) {
		var up = (peer.status == 'Connected');

		return [
			[ peer.fqdn || '-' ],
			[ peer.netbirdIp || '-' ],
			[ peerState(peer) ],
			[ up && peer.latency ? '%.1f ms'.format(peer.latency / 1e6) : '-' ],
			[ up ? '%1024.1mB / %1024.1mB'.format(peer.transferReceived, peer.transferSent) : '-' ],
			[ (peer.networks || []).join(', ') || '-' ]
		].map(function(text) { return E('span', {}, text) });
	}), E('em', {}, [ _('There are no peers.') ]));

	return table;
}

function renderStatus(res) {
	var nb = res.netbird,
	    nodes = [];

	if (!res.enabled)
		return [ E('p', {}, [ E('em', {}, [ _('NetBird is disabled. Select "Enable" below, then save and apply.') ]) ]) ];

	if (/^https?:\/\//.test(res.login_url))
		nodes.push(E('div', { 'class': 'alert-message warning' }, [
			E('p', {}, [ _('This router is not logged in. Open this page and log in:') ]),
			E('p', {}, [ E('a', { 'href': res.login_url, 'target': '_blank', 'rel': 'noopener noreferrer' }, [ res.login_url ]) ]),
			res.login_code ? E('p', {}, [ _('Code: %s').format(res.login_code) ]) : ''
		]));
	else if (res.error)
		nodes.push(E('div', { 'class': 'alert-message warning' }, [ E('p', {}, [ res.error ]) ]));

	if (!nb) {
		nodes.push(E('p', {}, [ E('em', {}, [ _('The NetBird service does not run or is starting.') ]) ]));
		return nodes;
	}

	var peers = nb.peers || {},
	    relays = nb.relays || {};

	nodes.push(E('table', { 'class': 'table' }, [
		row(_('Status'), nb.daemonStatus),
		row(_('Name'), nb.fqdn),
		row(_('NetBird IP'), [ nb.netbirdIp, nb.netbirdIpv6 ].filter(Boolean).join(', ')),
		row(_('Management'), link(nb.management)),
		row(_('Signal'), link(nb.signal)),
		row(_('Relays'), _('%d of %d available').format(relays.available || 0, relays.total || 0)),
		row(_('Peers'), _('%d of %d connected').format(peers.connected || 0, peers.total || 0)),
		row(_('WireGuard'), nb.netbirdIp ? (nb.usesKernelInterface ? _('Kernel') : _('Userspace')) : '-'),
		row(_('Version'), nb.daemonVersion)
	]));

	if (nb.netbirdIp) {
		nodes.push(E('h4', {}, [ _('Peers') ]));
		nodes.push(renderPeers(peers.details || []));
	}

	return nodes;
}

return view.extend({
	load: function() {
		return callStatus();
	},

	update: function() {
		return callStatus().then(L.bind(function(res) {
			this.show(res);
		}, this));
	},

	show: function(res) {
		var nb = res.netbird || {},
		    connected = (nb.daemonStatus == 'Connected'),
		    set = function(node, disabled) { node.disabled = disabled ? true : null };

		L.dom.content(this.statusNode, renderStatus(res));
		set(this.connectButton, !res.enabled || connected);
		set(this.disconnectButton, !res.netbird || !(connected || res.busy));
		set(this.logoutButton, !connected);
	},

	action: function(call) {
		return call().then(L.bind(function(res) {
			if (!res.success)
				ui.addNotification(null, E('p', {}, [ res.error || _('The command failed.') ]), 'error');

			return this.update();
		}, this)).catch(function(err) {
			ui.addNotification(null, E('p', {}, [ err.message ]), 'error');
		});
	},

	confirmLogout: function() {
		ui.showModal(_('Log out'), [
			E('p', {}, [ _('This removes the router from the NetBird network. If you reach the router through NetBird, you lose the connection.') ]),
			E('div', { 'class': 'right' }, [
				E('button', { 'class': 'btn', 'click': ui.hideModal }, [ _('Cancel') ]), ' ',
				E('button', {
					'class': 'btn cbi-button-negative',
					'click': ui.createHandlerFn(this, function() {
						return this.action(callLogout).then(ui.hideModal);
					})
				}, [ _('Log out') ])
			])
		]);
	},

	render: function(res) {
		var m, s, o;

		m = new form.Map('netbird', _('NetBird'),
			_('NetBird connects this router to your devices through WireGuard.'));

		s = m.section(form.NamedSection, 'main', 'netbird', _('Settings'));
		s.tab('general', _('General'));
		s.tab('advanced', _('Advanced'));

		o = s.taboption('general', form.Flag, 'enabled', _('Enable'));
		o.rmempty = false;

		o = s.taboption('general', form.Value, 'management_url', _('Management URL'),
			_('Change this only if you host your own NetBird server.'));
		o.placeholder = 'https://api.netbird.io:443';
		o.validate = function(section_id, value) {
			return (value == '' || /^https?:\/\/[^\s\/]+\/?$/.test(value)) || _('Enter a URL such as https://netbird.example.com:443.');
		};

		o = s.taboption('general', form.Value, 'setup_key', _('Setup key'),
			_('Leave this empty to log in with your browser.'));
		o.password = true;

		o = s.taboption('general', form.Value, 'hostname', _('Hostname'),
			_('Leave this empty to use the hostname of the router.'));
		o.datatype = 'hostname';

		o = s.taboption('general', form.Flag, 'client_routes', _('Use routes from other peers'));
		o.default = '1';
		o.rmempty = false;

		o = s.taboption('general', form.Flag, 'server_routes', _('Allow this router to be a routing peer'),
			_('Then set the networks, such as your LAN, in the NetBird dashboard.'));
		o.default = '1';
		o.rmempty = false;

		o = s.taboption('advanced', form.Flag, 'dns', _('Use NetBird DNS on the router'),
			_('NetBird changes /etc/resolv.conf of the router. This does not change DNS for LAN devices.'));
		o.rmempty = false;

		o = s.taboption('advanced', form.Flag, 'block_inbound', _('Block inbound connections'),
			_('Peers cannot connect to this router or to the networks behind it.'));
		o.rmempty = false;

		o = s.taboption('advanced', form.Flag, 'ssh', _('Allow NetBird SSH'));
		o.rmempty = false;

		o = s.taboption('advanced', form.Value, 'port', _('WireGuard port'));
		o.datatype = 'port';
		o.placeholder = '51820';

		o = s.taboption('advanced', form.Value, 'mtu', _('MTU'));
		o.datatype = 'range(576,8192)';
		o.placeholder = '1280';

		o = s.taboption('advanced', form.ListValue, 'log_level', _('Log level'));
		[ 'error', 'warn', 'info', 'debug', 'trace' ].forEach(function(level) { o.value(level) });
		o.default = 'info';

		this.statusNode = E('div');
		this.connectButton = E('button', {
			'class': 'btn cbi-button-action',
			'click': ui.createHandlerFn(this, 'action', callConnect)
		}, [ _('Connect') ]);
		this.disconnectButton = E('button', {
			'class': 'btn cbi-button-reset',
			'click': ui.createHandlerFn(this, 'action', callDisconnect)
		}, [ _('Disconnect') ]);
		this.logoutButton = E('button', {
			'class': 'btn cbi-button-negative',
			'click': ui.createHandlerFn(this, 'confirmLogout')
		}, [ _('Log out') ]);

		this.show(res);
		poll.add(L.bind(this.update, this), POLL_SECONDS);

		return m.render().then(L.bind(function(map) {
			map.insertBefore(E('div', { 'class': 'cbi-section' }, [
				E('h3', {}, [ _('Status') ]),
				this.statusNode,
				E('div', { 'class': 'right' }, [
					this.connectButton, ' ', this.disconnectButton, ' ', this.logoutButton
				])
			]), map.querySelector('.cbi-section'));

			return map;
		}, this));
	}
});
