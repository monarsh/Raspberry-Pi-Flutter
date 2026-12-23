'use strict';
'require view';
'require dom';
'require form';
'require poll';
'require rpc';
'require ui';

var callStatus = rpc.declare({
	object: 'luci.netbird',
	method: 'status'
});

var callConnect = rpc.declare({
	object: 'luci.netbird',
	method: 'connect',
	params: [ 'setup_key' ]
});

var callDisconnect = rpc.declare({
	object: 'luci.netbird',
	method: 'disconnect'
});

var callLogout = rpc.declare({
	object: 'luci.netbird',
	method: 'logout'
});

var stateNames = {
	Connected: _('Connected'),
	Connecting: _('Connecting'),
	Idle: _('Disconnected'),
	NeedsLogin: _('Not registered'),
	LoginFailed: _('Sign-in failed'),
	SessionExpired: _('Session expired')
};

function row(label, value) {
	return E('div', { 'class': 'tr' }, [
		E('div', { 'class': 'td left', 'width': '33%' }, [ label ]),
		E('div', { 'class': 'td left' }, [ value || '-' ])
	]);
}

function serverState(server) {
	if (!server || !server.url)
		return '-';

	return '%s (%s)'.format(server.url,
		server.connected ? _('connected') : (server.error || _('not connected')));
}

function renderPeers(peers) {
	var table = E('div', { 'class': 'table' }, [
		E('div', { 'class': 'tr table-titles' }, [
			E('div', { 'class': 'th' }, [ _('Peer') ]),
			E('div', { 'class': 'th' }, [ _('NetBird address') ]),
			E('div', { 'class': 'th' }, [ _('State') ]),
			E('div', { 'class': 'th' }, [ _('Path') ]),
			E('div', { 'class': 'th' }, [ _('Latency') ]),
			E('div', { 'class': 'th' }, [ _('Received / Sent') ])
		])
	]);

	peers.forEach(function(peer) {
		var on = (peer.status == 'Connected');

		table.appendChild(E('div', { 'class': 'tr' }, [
			E('div', { 'class': 'td', 'data-title': _('Peer') }, [ peer.fqdn || '-' ]),
			E('div', { 'class': 'td', 'data-title': _('NetBird address') }, [ peer.netbirdIp || '-' ]),
			E('div', { 'class': 'td', 'data-title': _('State') }, [ stateNames[peer.status] || peer.status ]),
			E('div', { 'class': 'td', 'data-title': _('Path') }, [ on ? peer.connectionType : '-' ]),
			E('div', { 'class': 'td', 'data-title': _('Latency') },
				[ on && peer.latency ? '%.1f ms'.format(peer.latency / 1e6) : '-' ]),
			E('div', { 'class': 'td', 'data-title': _('Received / Sent') },
				[ '%1024.1mB / %1024.1mB'.format(peer.transferReceived || 0, peer.transferSent || 0) ])
		]));
	});

	return table;
}

/* The output of "netbird up" contains the sign-in link and the error text. */
function renderUpLog(data) {
	var log = (data.up_log || '').trim(),
	    link = log.match(/https?:\/\/\S+/);

	if (data.up_running && link && /log in/i.test(log))
		return E('div', { 'class': 'alert-message notice' }, [
			E('p', {}, [ _('Open this link and sign in to add the router to your network:') ]),
			E('p', {}, [ E('a', { 'href': link[0], 'target': '_blank', 'rel': 'noreferrer noopener' }, [ link[0] ]) ])
		]);

	if (data.up_running)
		return E('p', { 'class': 'spinning' }, [ _('Connecting…') ]);

	if (/error|failed|does not answer/i.test(log))
		return E('div', { 'class': 'alert-message warning' }, [
			E('p', {}, [ _('The last connection attempt failed:') ]),
			E('pre', { 'style': 'white-space:pre-wrap' }, [ log ])
		]);

	return E([]);
}

function renderStatus(data) {
	if (!data.running)
		return E('p', {}, [ E('em', {}, [ _('The NetBird service is not running.') ]) ]);

	var st = data.status || {},
	    peers = st.peers || {},
	    relays = st.relays || {},
	    nodes = [ renderUpLog(data) ];

	nodes.push(E('div', { 'class': 'table' }, [
		row(_('State'), stateNames[st.daemonStatus] || st.daemonStatus || _('Unknown')),
		row(_('NetBird address'), st.netbirdIp),
		row(_('Name'), st.fqdn),
		row(_('Management server'), serverState(st.management)),
		row(_('Signal server'), serverState(st.signal)),
		row(_('Relays'), _('%d of %d available').format(relays.available || 0, relays.total || 0)),
		row(_('WireGuard'), st.netbirdIp ? (st.usesKernelInterface ? _('Kernel module') : _('Userspace (slow)')) : '-'),
		row(_('Version'), st.daemonVersion),
		row(_('Peers'), _('%d of %d connected').format(peers.connected || 0, peers.total || 0))
	]));

	if (peers.details && peers.details.length)
		nodes.push(renderPeers(peers.details));

	return E('div', {}, nodes);
}

return view.extend({
	load: function() {
		/* LuCI 19.07 finds its RPC address while the page loads. A call before
		   that goes to an invalid URL and never returns. */
		return Promise.resolve(L.probeRPCBaseURL ? L.probeRPCBaseURL() : null).then(function() {
			return L.resolveDefault(callStatus(), {});
		});
	},

	refresh: function() {
		return L.resolveDefault(callStatus(), null).then(function(data) {
			var node = document.getElementById('netbird-status');

			if (data && node)
				dom.content(node, renderStatus(data));
		});
	},

	handleConnect: function() {
		var input = document.getElementById('netbird-setup-key'),
		    self = this;

		return callConnect(input.value.trim()).then(function(res) {
			if (res && res.error) {
				ui.addNotification(null, E('p', {}, [ res.error ]), 'danger');
				return;
			}

			input.value = '';
			return self.refresh();
		});
	},

	handleCommand: function(call) {
		return call().then(L.bind(this.refresh, this));
	},

	handleLogout: function() {
		if (!confirm(_('Remove this router from the NetBird network? You must register it again to reconnect.')))
			return;

		return this.handleCommand(callLogout);
	},

	render: function(data) {
		var m, s, o;

		m = new form.Map('netbird', null);
		s = m.section(form.NamedSection, 'main', 'netbird', _('Settings'),
			_('Connected clients reconnect when you apply a change.'));
		s.addremove = false;

		o = s.option(form.Flag, 'enabled', _('Enable'));
		o.default = o.enabled;
		o.rmempty = false;

		o = s.option(form.Value, 'management_url', _('Management server'),
			_('Change this address only if you use a self-hosted server. A different server needs a new registration.'));
		o.placeholder = 'https://api.netbird.io:443';
		o.validate = function(section_id, value) {
			return (value == '' || /^https?:\/\/[^\s\/]+\S*$/.test(value)) ? true : _('Enter an http or https address.');
		};

		o = s.option(form.Value, 'hostname', _('Host name'),
			_('Name of this router in NetBird. Leave it empty to use the system name.'));
		o.datatype = 'hostname';

		o = s.option(form.Value, 'wireguard_port', _('WireGuard port'),
			_('Use a different port if another WireGuard interface already uses this one.'));
		o.datatype = 'port';
		o.placeholder = '51820';

		o = s.option(form.Flag, 'lan_access', _('LAN devices can use NetBird'),
			_('LAN devices reach NetBird peers through this router. Peers see the address of the router.'));

		o = s.option(form.Flag, 'block_lan_access', _('Block access to the LAN'),
			_('Peers cannot reach the LAN, also if a NetBird route permits it.'));

		o = s.option(form.Flag, 'disable_client_routes', _('Ignore routes from NetBird'),
			_('The router does not use networks that other peers offer.'));

		o = s.option(form.Flag, 'disable_server_routes', _('Do not route for other peers'),
			_('The router does not act as a routing peer.'));

		o = s.option(form.Flag, 'disable_dns', _('Do not change the router DNS'),
			_('NetBird replaces the DNS settings of the router if you clear this option.'));
		o.default = o.enabled;
		o.rmempty = false;

		o = s.option(form.ListValue, 'log_level', _('Log level'));
		[ 'error', 'warn', 'info', 'debug' ].forEach(function(level) { o.value(level); });
		o.default = 'info';

		return m.render().then(L.bind(function(mapNode) {
			poll.add(L.bind(this.refresh, this), 5);

			return E('div', {}, [
				E('h2', {}, [ _('NetBird') ]),
				E('div', { 'class': 'cbi-map-descr' },
					[ _('NetBird connects this router to a private WireGuard network.') ]),
				E('div', { 'class': 'cbi-section' }, [
					E('h3', {}, [ _('Status') ]),
					E('div', { 'id': 'netbird-status' }, [ renderStatus(data) ])
				]),
				E('div', { 'class': 'cbi-section' }, [
					E('h3', {}, [ _('Connection') ]),
					E('div', { 'class': 'cbi-value' }, [
						E('label', { 'class': 'cbi-value-title', 'for': 'netbird-setup-key' }, [ _('Setup key') ]),
						E('div', { 'class': 'cbi-value-field' }, [
							E('input', {
								'id': 'netbird-setup-key', 'type': 'password',
								'class': 'cbi-input-text', 'autocomplete': 'off'
							}),
							E('div', { 'class': 'cbi-value-description' },
								[ _('Necessary only for the first connection. Leave it empty to sign in with a browser. The router does not keep the key.') ])
						])
					]),
					E('div', { 'class': 'right' }, [
						E('button', { 'class': 'btn cbi-button cbi-button-apply', 'click': ui.createHandlerFn(this, 'handleConnect') },
							[ _('Connect') ]), ' ',
						E('button', { 'class': 'btn cbi-button', 'click': ui.createHandlerFn(this, 'handleCommand', callDisconnect) },
							[ _('Disconnect') ]), ' ',
						E('button', { 'class': 'btn cbi-button cbi-button-negative', 'click': ui.createHandlerFn(this, 'handleLogout') },
							[ _('Remove registration') ])
					])
				]),
				mapNode
			]);
		}, this));
	}
});
