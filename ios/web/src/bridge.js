// SPDX-License-Identifier: MIT
// Lios: the JavaScript side of the native bridge.
//
// Swift answers in the same page with `window.__nkRecv(json)`. Every request
// carries an id; a reply with that id settles it, a reply with a "t" and an
// id the adapters listen on is an event (net.data, disk.read...). Bytes cross
// as base64: the kernel's devices are low-rate next to the JIT, and it keeps
// one code path for everything WebKit can carry.
//
// No native side (a desktop browser, `npm run dev`): requests fail, and the
// page says so instead of pretending it booted.

const encoder = new TextEncoder();

/** Bytes to base64, in chunks (a 64 KiB spread overflows an argument list). */
export function toB64(u8) {
	let s = "";
	for (let i = 0; i < u8.length; i += 0x8000) s += String.fromCharCode.apply(null, u8.subarray(i, i + 0x8000));
	return btoa(s);
}

/** Base64 to bytes. */
export function fromB64(s) {
	const bin = atob(s);
	const u8 = new Uint8Array(bin.length);
	for (let i = 0; i < bin.length; i++) u8[i] = bin.charCodeAt(i);
	return u8;
}

/** A transport error the guest's stack turns into EHOSTUNREACH / ECONNREFUSED by `code`. */
export function connError(code, message) {
	const e = new Error(message);
	e.code = code;
	return e;
}

export class NativeBridge {
	#seq = 1;
	#pending = new Map();
	#listeners = new Map();
	#closed = false;

	constructor() {
		this.native = typeof window !== "undefined" && !!window.webkit?.messageHandlers?.nk;
		globalThis.__nkRecv = (json) => this.#recv(json);
	}

	/** An id two peers agree on (net connections, UDP flows, disk requests). */
	id() {
		return this.#seq++;
	}

	/** Fire and forget. */
	post(msg) {
		if (!this.native) return;
		try {
			window.webkit.messageHandlers.nk.postMessage(msg);
		} catch (e) {
			console.error("bridge post failed", e);
		}
	}

	/** A request that Swift settles with a reply of the same id. */
	call(msg) {
		const id = this.id();
		msg.id = id;
		if (!this.native) return Promise.reject(new Error("not running inside Lios"));
		return new Promise((resolve, reject) => {
			this.#pending.set(id, { resolve, reject });
			this.post(msg);
		});
	}

	/** One handler per event kind ("net", "udp", "disk", "log", "app"). */
	on(kind, fn) {
		this.#listeners.set(kind, fn);
		return () => {
			if (this.#listeners.get(kind) === fn) this.#listeners.delete(kind);
		};
	}

	/** Tell the native shell what the runtime is doing (boot stage, support, exit). */
	event(name, data) {
		this.post({ t: "app.event", name, data: data ?? null });
	}

	log(msg) {
		this.post({ t: "log", msg: String(msg) });
	}

	close() {
		this.#closed = true;
		for (const { reject } of this.#pending.values()) reject(new Error("bridge closed"));
		this.#pending.clear();
	}

	#recv(json) {
		if (this.#closed) return;
		let m;
		try {
			m = typeof json === "string" ? JSON.parse(json) : json;
		} catch {
			return;
		}
		const pending = m.id !== undefined ? this.#pending.get(m.id) : undefined;
		if (pending) {
			this.#pending.delete(m.id);
			if (m.error) pending.reject(connError(m.code ?? "EIO", m.error));
			else pending.resolve(m);
			return;
		}
		const fn = this.#listeners.get(m.t.split(".")[0]);
		if (fn) fn(m);
	}
}

/** Console text for a runtime error, for the terminal and the native log. */
export function errorText(e) {
	return e && e.stack ? String(e.stack) : String(e);
}

export { encoder };
