// SPDX-License-Identifier: MIT
import { fromB64, toB64 } from "./bridge.js";

function openFile(bridge, handle) {
	return {
		async read(offset, length) {
			const r = await bridge.call({ t: "fs.read", handle, off: offset, len: length });
			return fromB64(r.b);
		},
		async write(offset, data) {
			const u8 = data instanceof Uint8Array ? data : new Uint8Array(data);
			const r = await bridge.call({ t: "fs.write", handle, off: offset, b: toB64(u8) });
			return r.written ?? u8.byteLength;
		},
		async getattr() {
			const r = await bridge.call({ t: "fs.fileGetattr", handle });
			return r.attr;
		},
		async setattr(attr) {
			await bridge.call({
				t: "fs.fileSetattr",
				handle,
				size: attr.size ?? null,
				mode: attr.mode ?? null,
			});
		},
		async fsync() {
			await bridge.call({ t: "fs.fsync", handle });
		},
		async close() {
			await bridge.call({ t: "fs.close", handle });
		},
	};
}

export function createHostFs(bridge) {
	return {
		async getattr(path) {
			const r = await bridge.call({ t: "fs.getattr", path });
			return r.attr;
		},
		async readdir(path) {
			const r = await bridge.call({ t: "fs.readdir", path });
			return r.entries;
		},
		async open(path, flags) {
			const r = await bridge.call({
				t: "fs.open",
				path,
				read: !!flags?.read,
				write: !!flags?.write,
				truncate: !!flags?.truncate,
				append: !!flags?.append,
			});
			return openFile(bridge, r.handle);
		},
		async create(path, mode) {
			const r = await bridge.call({ t: "fs.create", path, mode });
			return openFile(bridge, r.handle);
		},
		async mkdir(path, mode) {
			await bridge.call({ t: "fs.mkdir", path, mode });
		},
		async symlink(path, target) {
			await bridge.call({ t: "fs.symlink", path, target });
		},
		async readlink(path) {
			const r = await bridge.call({ t: "fs.readlink", path });
			return r.target;
		},
		async remove(path, dir) {
			await bridge.call({ t: "fs.remove", path, dir: !!dir });
		},
		async rename(from, to) {
			await bridge.call({ t: "fs.rename", from, to });
		},
		async setattr(path, attr) {
			await bridge.call({
				t: "fs.setattr",
				path,
				size: attr.size ?? null,
				mode: attr.mode ?? null,
			});
		},
		async statfs() {
			const r = await bridge.call({ t: "fs.statfs" });
			return r.stat;
		},
	};
}
