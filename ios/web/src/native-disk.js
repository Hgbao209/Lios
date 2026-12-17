// SPDX-License-Identifier: MIT
// Lios: the guest's data disk (the ext4 image labelled kwdata) as a real file
// in the app's container, through DiskHost.swift. The SDK's BlockDevice
// interface (js/core/block.ts) is all it implements, so the kernel's kwblk
// driver uses it exactly as it uses FileDisk on Node.
//
// The image is made on first use from the template the kernel bundle carries
// (bundledBoot(module).datadisk, a kwsparse image): its non-zero blocks are
// written at their offsets, so the file starts out sparse.

import { F_FLUSH } from "../sdk/web.mjs";
import { connError, fromB64, toB64 } from "./bridge.js";

/**
 * Open (or create) the data disk.
 * @param bridge the native bridge
 * @param boot `bundledBoot(module)` of the kernel the run boots
 * @param name the file name under the app's disks directory
 * @returns the BlockDevice, or null when there is no template and no disk
 */
export async function openNativeDisk(bridge, boot, name = "data.img", maxBytes = 0) {
	let size = (await bridge.call({ t: "disk.stat", name })).size ?? 0;
	if (!size) {
		const template = boot?.datadisk;
		if (!template) return null;
		const { decodeKwsparse, gunzipIfNeeded } = await import("../sdk/web.mjs");
		const img = decodeKwsparse(await gunzipIfNeeded(template));
		const blocks = img.indices.map((index, i) => ({ off: index * img.blockSize, b: toB64(img.block(i)) }));
		size = Math.max(img.size, Number(maxBytes) || 0);
		await bridge.call({ t: "disk.create", name, size, blocks });
	} else if (Number(maxBytes) > size) {
		const res = await bridge.call({ t: "disk.resize", name, size: Number(maxBytes) });
		size = res.size ?? size;
	}
	const { handle } = await bridge.call({ t: "disk.open", name });

	let queue = Promise.resolve();
	const serial = (fn) => {
		const p = queue.then(fn, fn);
		queue = p.catch(() => {});
		return p;
	};

	let flushSeq = 0;
	let flushedSeq = 0;
	let waiters = [];
	const markFlushed = (seq) => {
		if (seq <= flushedSeq) return;
		flushedSeq = seq;
		waiters = waiters.filter((w) => {
			if (w.after < seq) {
				w.resolve();
				return false;
			}
			return true;
		});
	};

	const device = {
		size,
		flags: F_FLUSH,
		persistent: true,
		get flushSeq() {
			return flushSeq;
		},
		whenFlushed(after) {
			if (flushedSeq > after) return Promise.resolve();
			return new Promise((resolve) => waiters.push({ after, resolve }));
		},
		read(off, views) {
			const len = views.reduce((n, v) => n + v.length, 0);
			if (!len) return;
			return serial(async () => {
				const { b } = await bridge.call({ t: "disk.read", handle, off, len });
				const bytes = fromB64(b);
				if (bytes.length !== len) throw connError("EIO", `short read: ${bytes.length} of ${len} bytes at ${off}`);
				let at = 0;
				for (const v of views) {
					v.set(bytes.subarray(at, at + v.length));
					at += v.length;
				}
			});
		},
		write(off, views) {
			if (!views.length) return;
			// One request per view: the kernel's views are usually one per segment.
			return serial(async () => {
				let at = off;
				for (const v of views) {
					if (v.length) await bridge.call({ t: "disk.write", handle, off: at, b: toB64(v) });
					at += v.length;
				}
			});
		},
		flush() {
			const seq = ++flushSeq;
			return serial(() => bridge.call({ t: "disk.flush", handle })).then(
				() => markFlushed(seq),
				(e) => {
					markFlushed(seq);
					throw e;
				},
			);
		},
		close() {
			bridge.post({ t: "disk.close", handle });
		},
	};
	return device;
}
