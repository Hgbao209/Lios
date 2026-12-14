// SPDX-License-Identifier: MIT
// Lios: the SDK's NetBackend over the native network stack (NetHost.swift,
// Network.framework). The guest's TCP goes to a real NWConnection, UDP to a
// connected UDP socket, and names resolve with getaddrinfo on the device —
// no Wisp proxy and no host sockets in between, which is what a page needs
// and an app does not.
//
// The backend contract is js/core/net.ts's: connect() returns the connection
// at once and reports through events; nothing here may block.

import { connError, fromB64, toB64 } from "./bridge.js";

export function nativeBackend(bridge) {
	const conns = new Map();
	const udps = new Map();
	let closed = false;

	bridge.on("net", (m) => {
		const c = conns.get(m.id);
		if (!c) return;
		switch (m.t) {
			case "net.connect":
				c.ev.onConnect();
				break;
			case "net.data":
				if (!c.paused) c.ev.onData(fromB64(m.b));
				else c.q.push(fromB64(m.b));
				break;
			case "net.drain":
				c.buffered = m.buffered ?? 0;
				c.ev.onDrain();
				break;
			case "net.end":
				c.ev.onEnd();
				break;
			case "net.close":
				conns.delete(m.id);
				c.closed = true;
				c.ev.onClose(m.error ? connError(m.code ?? "ECONNRESET", m.error) : null);
				break;
		}
	});

	bridge.on("udp", (m) => {
		const u = udps.get(m.id);
		if (!u || u.closed) return;
		switch (m.t) {
			case "udp.message":
				u.ev.onMessage(fromB64(m.b));
				break;
			case "udp.close":
				udps.delete(m.id);
				u.closed = true;
				u.ev.onClose(m.error ? connError(m.code ?? "ECONNREFUSED", m.error) : null);
				break;
		}
	});

	return {
		connect({ host, port }, ev) {
			const id = bridge.id();
			const c = { id, ev, closed: false, paused: false, buffered: 0, q: [] };
			conns.set(id, c);
			if (closed) {
				queueMicrotask(() => ev.onClose(connError("ENETDOWN", "the network is off")));
			} else {
				bridge.post({ t: "net.connect", id, host, port });
			}
			return {
				write(data) {
					if (c.closed) return;
					c.buffered += data.length;
					bridge.post({ t: "net.write", id, b: toB64(data) });
				},
				end() {
					if (!c.closed) bridge.post({ t: "net.end", id });
				},
				destroy() {
					if (c.closed) return;
					c.closed = true;
					conns.delete(id);
					bridge.post({ t: "net.destroy", id });
				},
				pause() {
					c.paused = true;
					bridge.post({ t: "net.pause", id });
				},
				resume() {
					c.paused = false;
					bridge.post({ t: "net.resume", id });
					for (const b of c.q.splice(0)) ev.onData(b);
				},
				get buffered() {
					return c.buffered;
				},
			};
		},

		udp({ host, port }, ev) {
			const id = bridge.id();
			const u = { id, ev, closed: false };
			udps.set(id, u);
			bridge.post({ t: "udp.open", id, host, port });
			return {
				send(data) {
					if (!u.closed) bridge.post({ t: "udp.send", id, b: toB64(data) });
				},
				close() {
					if (u.closed) return;
					u.closed = true;
					udps.delete(id);
					bridge.post({ t: "udp.close", id });
				},
			};
		},

		async lookup(name) {
			const r = await bridge.call({ t: "lookup", name });
			if (!r.addrs?.length) throw connError("ENOTFOUND", `no address for ${name}`);
			return r.addrs;
		},

		close() {
			closed = true;
			bridge.post({ t: "net.shutdown" });
			for (const c of conns.values()) {
				c.closed = true;
				c.ev.onClose(null);
			}
			conns.clear();
			for (const u of udps.values()) {
				u.closed = true;
				u.ev.onClose(null);
			}
			udps.clear();
		},
	};
}
