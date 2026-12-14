// SPDX-License-Identifier: MIT
// Lios: the runtime the app's WKWebView runs. It boots unkernel's kernel
// (the published SDK's unkernel.wasm, served from the app bundle) with the
// native network and data disk, and gives it a terminal. Nothing else of the
// page is the app's UI: the shell around this view is UIKit.
//
// The native side reads `window.__lios` to drive the app (keys, power, the
// status line) and XCTest reads it to verify a boot.

import { WTerm } from "@wterm/dom";
import { bundledBoot, checkSupport, createKernel, decodeSnapshot, encodeSnapshot, loadKernelModule } from "../sdk/web.mjs";
import { errorText, fromB64, NativeBridge, toB64 } from "./bridge.js";
import { openNativeDisk } from "./native-disk.js";
import { nativeBackend } from "./native-net.js";

const bootEl = document.getElementById("boot");
const bridge = new NativeBridge();

// A page that cannot start says why in the native log, not only on screen.
addEventListener("error", (e) => bridge.log(`${e.message} at ${e.filename}:${e.lineno}`));
addEventListener("unhandledrejection", (e) => bridge.log(`unhandled rejection: ${e.reason?.message ?? e.reason}`));

/** Everything after boot, as text, for the native log and the tests. */
const console_ = { text: "", decoder: new TextDecoder() };
const keep = (s) => {
	console_.text = (console_.text + s).slice(-200_000);
};

const term = new WTerm(document.createElement("div"), {
	wasmUrl: "../vendor/wterm/wterm.wasm",
	renderer: "dom",
	autoResize: true,
	onData: (data) => state.vm?.write(data),
	onResize: (cols, rows) => state.vm?.resize(cols, rows),
});
document.getElementById("term").appendChild(term.element);

const state = {
	/** Why the runtime could not start, if it could not. */
	error: null,
	/** checkSupport()'s report: the JSPI the kernel needs, taken from this engine. */
	support: null,
	booted: false,
	exiting: null,
	vm: null,
	console: console_.text,
};

const write = (s) => {
	term.write(s);
	keep(s);
};

function progress(stage) {
	bootEl.textContent = typeof stage === "string" ? stage : (stage.stage ?? "");
	bridge.event("progress", stage);
}

/** Narrow `state.error` into a string that survives the page. */
function fail(e) {
	state.error = e?.message ?? String(e);
	write(`\r\n\x1b[31mlios: ${state.error}\x1b[0m\r\n`);
	bridge.event("error", state.error);
	state.vm?.stop?.();
}



async function loadSnapshotBytes() {
	const r = await bridge.call({ t: "snapshot.load" });
	if (!r.b) return null;
	return fromB64(r.b);
}

async function saveSnapshot(vm) {
	const snap = await vm.snapshot({ stop: true });
	const bytes = encodeSnapshot(snap);
	await bridge.call({ t: "snapshot.save", b: toB64(bytes) });
	bridge.event("snapshot", { saved: bytes.length });
	return bytes.length;
}

async function boot() {
	const settings = await bridge.call({ t: "settings" });
	// The asset server keys every path on a per-launch token; the distro path
	// the settings store hands us ("/distros/x.erofs") has none, so prefix it.
	if (typeof settings.distro === "string" && settings.distro.startsWith("/")) {
		const m = location.pathname.match(/^\/s\/([^/]+)\//);
		if (m) settings.distro = `/s/${m[1]}${settings.distro}`;
	}
	progress("checking this engine");
	const support = await checkSupport();
	state.support = support;
	bridge.event("support", support);
	if (!support.ok) {
		bootEl.classList.add("gone");
		throw new Error(support.problems.join("; "));
	}

	progress("loading the kernel");
	await term.init();
	const kernel = await loadKernelModule("../sdk/unkernel.wasm", { onProgress: (p) => progress(p) });
	bootEl.classList.add("gone");

	let disk = null;
	try {
		disk = await openNativeDisk(bridge, bundledBoot(kernel));
	} catch (e) {
		// A broken data disk must not keep the base system from booting.
		write(`\r\n\x1b[33mlios: data disk: ${e?.message ?? e}\x1b[0m\r\n`);
		bridge.log(`data disk: ${e?.name ?? "Error"}: ${e?.message ?? e}`);
	}

	let restoreSnap = null;
	if (settings.hasSnapshot) {
		try {
			const bytes = await loadSnapshotBytes();
			if (bytes) restoreSnap = decodeSnapshot(bytes);
		} catch (e) { bridge.log(`snapshot load: ${e?.message ?? e}`); }
	}
	progress("booting");
	const swapOpts = {};
	if (settings.swap === "zram") swapOpts.zram = settings.swapMiB ?? true;
	if (settings.swap === "zswap") swapOpts.zswap = settings.swapMiB ?? true;
	const vm = await createKernel({
		kernel,
		restore: restoreSnap ?? undefined,
		distro: settings.distro ?? undefined,
		memoryMiB: settings.memMiB,
		memoryFallbackMiB: [512, 384, 256, 192, 128],
		cpus: settings.cpus ?? 1,
		...swapOpts,
		jit: settings.jit !== false,
		net: settings.net ? nativeBackend(bridge) : undefined,
		disks: disk ? [disk] : undefined,
		onDiskError: (index, e) => bridge.log(`disk ${index}: ${errorText(e)}`),
		onProgress: progress,
	});
	state.vm = vm;
	bridge.event("booted", { memMiB: settings.memMiB, stderr: null });
	vm.onOutput((bytes) => {
		term.write(bytes);
		keep(console_.decoder.decode(bytes, { stream: true }));
		state.console = console_.text;
	});
	vm.exited.then((r) => {
		state.exiting = r;
		bridge.event("exit", { code: r.code, kind: r.kind, reason: r.reason });
	});
	console_.text = "";
}

Object.assign(globalThis, {
	__lios: {
		state,
		boot,
		// Called by the native shell's keyboard accessory.
		send(text) {
			state.vm?.write(text);
			term.focus();
		},
		resize(cols, rows) {
			state.vm?.resize(cols, rows);
		},
		async exec(file, args = []) {
			if (!state.vm) throw new Error("not booted");
			return state.vm.exec(file, args);
		},
		sync() {
			return state.vm?.sync();
		},
		stop() {
			state.vm?.stop();
		},
		async snapshot() {
			if (!state.vm) throw new Error("not booted");
			return await saveSnapshot(state.vm);
		},
	},
});

boot().then(
	() => {
		state.booted = true;
		bridge.event("ready", {});
	},
	(e) => {
		fail(e);
		bridge.event("failed", { error: state.error });
	},
);
