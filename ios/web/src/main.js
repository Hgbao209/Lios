// SPDX-License-Identifier: MIT
// Lios: the runtime the app's WKWebView runs. It boots unkernel's kernel
// (the published SDK's unkernel.wasm, served from the app bundle) with the
// native network, data disk, host filesystem (/mnt/ios), and gives it
// multi-tab terminals. Nothing else of the page is the app's UI: the shell
// around this view is UIKit.

import { WTerm } from "@wterm/dom";
import { bundledBoot, checkSupport, createKernel, decodeSnapshot, domCodeToLinux, encodeSnapshot, loadKernelModule } from "../sdk/web.mjs";
import { errorText, fromB64, NativeBridge, toB64 } from "./bridge.js";
import { createDesktopWM } from "./desktop-wm.js";
import { createHostFs } from "./host-fs.js";
import { openNativeDisk } from "./native-disk.js";
import { nativeBackend } from "./native-net.js";
import { createCalculatorApp, createClockApp, createFilesApp, createMonitorApp, createSettingsApp, createWebPreviewApp } from "./wm-apps.js";
import { WM_APP_ICONS, WM_ICONS } from "./wm-icons.js";

const bootEl = document.getElementById("boot");
const tabsEl = document.getElementById("tabs");
const termContainer = document.getElementById("term");
const guiOverlay = document.getElementById("gui-overlay");
const guiDisplayWrap = document.getElementById("gui-display-wrap");
const guiCanvas = document.getElementById("gui-canvas");
const guiEmpty = document.getElementById("gui-empty");
const guiKbdInput = document.getElementById("gui-kbd-input");
const guiCtx = guiCanvas?.getContext?.("2d") || null;

guiDisplayWrap.style.display = "block";

let guiVisible = false;
let guiRaf = 0;
let guiFrameBuf = null;
let guiImageData = null;
let guiLastSeq = -1;
let guiDisplayMode = null;
let guiShellCount = 0;

function desiredDisplaySize() {
	const w = Math.max(640, Math.min(1024, Math.round(window.innerWidth || 800)));
	const h = Math.max(480, Math.min(1280, Math.round(window.innerHeight || 600)));
	return { width: w, height: h };
}

function guiRenderLoop() {
	if (!guiVisible) {
		guiRaf = 0;
		return;
	}
	const vm = state.vm;
	if (vm && guiCtx) {
		try {
			const seq = typeof vm.frameSeq === "number" ? vm.frameSeq : -1;
			if (seq !== guiLastSeq || !guiImageData) {
				const frame = vm.frame?.(guiFrameBuf ?? undefined);
				if (frame && frame.data && frame.width > 0 && frame.height > 0) {
					guiLastSeq = seq;
					guiEmpty?.classList.add("hidden");
					if (guiCanvas.width !== frame.width || guiCanvas.height !== frame.height) {
						guiCanvas.width = frame.width;
						guiCanvas.height = frame.height;
						guiImageData = new ImageData(frame.width, frame.height);
						guiFrameBuf = guiImageData.data;
					}
					if (frame.data !== guiImageData.data) {
						guiImageData.data.set(frame.data);
					}
					guiCtx.putImageData(guiImageData, 0, 0);
				}
			}
		} catch {}
	}
	guiRaf = requestAnimationFrame(guiRenderLoop);
}

function openUtilityWindow({ id, title, shortTitle, icon, w, h, factory }) {
	if (desktopWM.focusWindow(id)) return;
	const instance = factory();
	desktopWM.createWindow({
		id,
		title,
		shortTitle,
		icon,
		w,
		h,
		content: instance.el,
		onClose: () => instance.destroy?.(),
	});
}

const desktopWM = createDesktopWM({
	root: guiOverlay,
	displayContent: guiDisplayWrap,
	onExit: () => closeGui(),
	onOpenKeyboard: () => guiKbdInput?.focus?.(),
	onSyncDisk: () => syncAndFlush(),
	getFontSize: () => currentFontSize,
	setFontSize: (px) => applyFontSize(px, true, true),
	apps: [
		{
			key: "terminal",
			appIcon: WM_APP_ICONS.terminal,
			icon: WM_ICONS.terminal,
			label: "Terminal",
			open: () => spawnDesktopTerminal(),
		},
		{
			key: "files",
			appIcon: WM_APP_ICONS.files,
			icon: WM_ICONS.folder,
			label: "Files",
			open: () => openUtilityWindow({
				id: "app-files",
				title: "Files (/mnt/ios)",
				shortTitle: "Files",
				icon: WM_ICONS.folder,
				factory: () => createFilesApp(bridge),
			}),
		},
		{
			key: "web",
			appIcon: WM_APP_ICONS.web,
			icon: WM_ICONS.globe,
			label: "Web Preview",
			open: () => openUtilityWindow({
				id: "app-web",
				title: "Web Preview",
				shortTitle: "Web",
				icon: WM_ICONS.globe,
				factory: () => createWebPreviewApp(() => globalThis.__lios.listeningPorts()),
			}),
		},
		{
			key: "display",
			appIcon: WM_APP_ICONS.display,
			icon: WM_ICONS.monitor,
			label: "Display",
			open: () => desktopWM.focusWindow("display"),
		},
		{
			key: "monitor",
			appIcon: WM_APP_ICONS.monitor,
			icon: WM_ICONS.activity,
			label: "Monitor",
			open: () => openUtilityWindow({
				id: "app-monitor",
				title: "Activity Monitor",
				shortTitle: "Monitor",
				icon: WM_ICONS.activity,
				factory: () => createMonitorApp(() => state.vm, () => syncAndFlush()),
			}),
		},
		{
			key: "calc",
			appIcon: WM_APP_ICONS.calc,
			icon: WM_ICONS.calculator,
			label: "Calculator",
			open: () => openUtilityWindow({
				id: "app-calc",
				title: "Calculator",
				shortTitle: "Calc",
				icon: WM_ICONS.calculator,
				w: 300,
				h: 430,
				factory: () => createCalculatorApp(),
			}),
		},
		{
			key: "clock",
			appIcon: WM_APP_ICONS.clock,
			icon: WM_ICONS.clock,
			label: "Clock",
			open: () => openUtilityWindow({
				id: "app-clock",
				title: "Clock",
				shortTitle: "Clock",
				icon: WM_ICONS.clock,
				w: 310,
				h: 400,
				factory: () => createClockApp(),
			}),
		},
		{
			key: "settings",
			appIcon: WM_APP_ICONS.settings,
			icon: WM_ICONS.settings,
			label: "Settings",
			open: () => openUtilityWindow({
				id: "app-settings",
				title: "WM Settings",
				shortTitle: "Settings",
				icon: WM_ICONS.settings,
				w: 310,
				h: 320,
				factory: () => createSettingsApp({
					wm: desktopWM,
					getFontSize: () => currentFontSize,
					setFontSize: (px) => applyFontSize(px, true, true),
					onSyncDisk: () => syncAndFlush(),
				}),
			}),
		},
	],
});

async function spawnDesktopTerminal() {
	if (!state.vm) return;
	guiShellCount += 1;
	const holder = document.createElement("div");
	holder.style.width = "100%";
	holder.style.height = "100%";
	let pty = null;
	const term = new WTerm(document.createElement("div"), {
		wasmUrl: "../vendor/wterm/wterm.wasm",
		renderer: "dom",
		autoResize: true,
		onData: (data) => pty?.write(data),
		onResize: (cols, rows) => pty?.resize(cols, rows),
	});
	holder.appendChild(term.element);
	const win = desktopWM.createWindow({
		title: `Terminal ${guiShellCount}`,
		shortTitle: `Term ${guiShellCount}`,
		icon: WM_ICONS.terminal,
		content: holder,
		onClose: () => {
			try { pty?.close?.(); } catch {}
		},
		onFocus: () => {
			try { term.focus(); } catch {}
		},
		onResize: () => {
			try { term.fit(); } catch {}
		},
	});
	await term.init();
	term.element.style.setProperty("--term-font-size", `${currentFontSize}px`);
	term.element.style.setProperty("--term-row-height", `${Math.ceil(currentFontSize * 1.25)}px`);
	try {
		term.fit();
		pty = await state.vm.spawn(undefined, undefined, {
			user: bootSettings?.accountUser || "root",
			cols: term.cols || 80,
			rows: term.rows || 24,
		});
		(async () => {
			const reader = pty.output.getReader();
			try {
				while (true) {
					const { value, done } = await reader.read();
					if (done) break;
					if (value) term.write(value);
				}
			} catch {} finally {
				desktopWM.closeWindow(win.id);
			}
		})();
	} catch (e) {
		term.write(`\r\n\x1b[31mlios: spawn failed: ${e?.message ?? e}\x1b[0m\r\n`);
	}
}

function openGui() {
	guiVisible = true;
	desktopWM.show();
	if (guiDisplayMode) guiEmpty?.classList.add("hidden");
	else guiEmpty?.classList.remove("hidden");
	if (!guiRaf) guiRaf = requestAnimationFrame(guiRenderLoop);
}

function closeGui() {
	guiVisible = false;
	desktopWM.hide();
	if (guiRaf) {
		cancelAnimationFrame(guiRaf);
		guiRaf = 0;
	}
	guiKbdInput?.blur?.();
	activeTab()?.term?.focus?.();
}

function guiNormCoords(touch) {
	const rect = guiCanvas.getBoundingClientRect();
	if (!rect.width || !rect.height) return null;
	const cw = guiCanvas.width || rect.width;
	const ch = guiCanvas.height || rect.height;
	const scale = Math.min(rect.width / cw, rect.height / ch);
	const dw = cw * scale;
	const dh = ch * scale;
	const ox = rect.left + (rect.width - dw) / 2;
	const oy = rect.top + (rect.height - dh) / 2;
	const x = (touch.clientX - ox) / dw;
	const y = (touch.clientY - oy) / dh;
	if (x < 0 || x > 1 || y < 0 || y > 1) return null;
	return { x: Math.max(0, Math.min(1, x)), y: Math.max(0, Math.min(1, y)) };
}

{
	const BTN_LEFT = 0x110;
	let lastX = 0;
	let lastY = 0;

	guiCanvas?.addEventListener("touchstart", (e) => {
		if (!state.vm?.input || e.touches.length !== 1) return;
		e.preventDefault();
		const t = e.touches[0];
		lastX = t.clientX;
		lastY = t.clientY;
		const pt = guiNormCoords(t);
		if (state.vm.input.tabletOpen && pt) {
			state.vm.input.moveTo(pt.x, pt.y);
			state.vm.input.tabletButton(BTN_LEFT, true);
		} else if (state.vm.input.mouseOpen) {
			state.vm.input.button(BTN_LEFT, true);
		}
	}, { passive: false });

	guiCanvas?.addEventListener("touchmove", (e) => {
		if (!state.vm?.input || e.touches.length !== 1) return;
		e.preventDefault();
		const t = e.touches[0];
		const dx = t.clientX - lastX;
		const dy = t.clientY - lastY;
		lastX = t.clientX;
		lastY = t.clientY;
		const pt = guiNormCoords(t);
		if (state.vm.input.tabletOpen && pt) {
			state.vm.input.moveTo(pt.x, pt.y);
		} else if (state.vm.input.mouseOpen) {
			state.vm.input.move(dx, dy);
		}
	}, { passive: false });

	const endTouch = () => {
		if (!state.vm?.input) return;
		if (state.vm.input.tabletOpen) state.vm.input.tabletButton(BTN_LEFT, false);
		else if (state.vm.input.mouseOpen) state.vm.input.button(BTN_LEFT, false);
	};
	guiCanvas?.addEventListener("touchend", endTouch, { passive: true });
	guiCanvas?.addEventListener("touchcancel", endTouch, { passive: true });

	guiKbdInput?.addEventListener("keydown", (e) => {
		if (!state.vm?.input?.keyboardOpen) return;
		const code = typeof domCodeToLinux === "function" ? domCodeToLinux(e.code) : 0;
		if (code) {
			state.vm.input.key(code, true);
			e.preventDefault();
		}
	});
	guiKbdInput?.addEventListener("keyup", (e) => {
		if (!state.vm?.input?.keyboardOpen) return;
		const code = typeof domCodeToLinux === "function" ? domCodeToLinux(e.code) : 0;
		if (code) {
			state.vm.input.key(code, false);
			e.preventDefault();
		}
	});
}
const bridge = new NativeBridge();

addEventListener("error", (e) => bridge.log(`${e.message} at ${e.filename}:${e.lineno}`));
addEventListener("unhandledrejection", (e) => bridge.log(`unhandled rejection: ${e.reason?.message ?? e.reason}`));

const console_ = { text: "", decoder: new TextDecoder() };
const keep = (s) => {
	console_.text = (console_.text + s).slice(-200_000);
};

// MARK: - Themes

const THEMES = {
	default: {
		bg: "#1e1e1e", fg: "#d4d4d4", cursor: "#aeafad", light: false,
		colors: ["#1e1e1e", "#f44747", "#6a9955", "#d7ba7d", "#569cd6", "#c586c0", "#4ec9b0", "#d4d4d4", "#808080", "#f44747", "#6a9955", "#d7ba7d", "#569cd6", "#c586c0", "#4ec9b0", "#ffffff"],
	},
	"tokyo-night": {
		bg: "#1a1b26", fg: "#c0caf5", cursor: "#c0caf5", light: false,
		colors: ["#15161e", "#f7768e", "#9ece6a", "#e0af68", "#7aa2f7", "#bb9af7", "#7dcfff", "#a9b1d6", "#414868", "#f7768e", "#9ece6a", "#e0af68", "#7aa2f7", "#bb9af7", "#7dcfff", "#c0caf5"],
	},
	dracula: {
		bg: "#282a36", fg: "#f8f8f2", cursor: "#f8f8f2", light: false,
		colors: ["#21222c", "#ff5555", "#50fa7b", "#f1fa8c", "#bd93f9", "#ff79c6", "#8be9fd", "#f8f8f2", "#6272a4", "#ff6e6e", "#69ff94", "#ffffa5", "#d6acff", "#ff92df", "#a4ffff", "#ffffff"],
	},
	nord: {
		bg: "#2e3440", fg: "#d8dee9", cursor: "#d8dee9", light: false,
		colors: ["#3b4252", "#bf616a", "#a3be8c", "#ebcb8b", "#81a1c1", "#b48ead", "#88c0d0", "#e5e9f0", "#4c566a", "#bf616a", "#a3be8c", "#ebcb8b", "#81a1c1", "#b48ead", "#8fbcbb", "#eceff4"],
	},
	"solarized-dark": {
		bg: "#002b36", fg: "#839496", cursor: "#93a1a1", light: false,
		colors: ["#073642", "#dc322f", "#859900", "#b58900", "#268bd2", "#d33682", "#2aa198", "#eee8d5", "#002b36", "#cb4b16", "#586e75", "#657b83", "#839496", "#6c71c4", "#93a1a1", "#fdf6e3"],
	},
	monokai: {
		bg: "#272822", fg: "#f8f8f2", cursor: "#f8f8f0", light: false,
		colors: ["#272822", "#f92672", "#a6e22e", "#f4bf75", "#66d9ef", "#ae81ff", "#a1efe4", "#f8f8f2", "#75715e", "#f92672", "#a6e22e", "#f4bf75", "#66d9ef", "#ae81ff", "#a1efe4", "#f9f8f5"],
	},
	light: {
		bg: "#f8f9fa", fg: "#212529", cursor: "#212529", light: true,
		colors: ["#212529", "#c92a2a", "#2b8a3e", "#e67700", "#1864ab", "#862e9c", "#0b7285", "#dee2e6", "#868e96", "#e03131", "#2f9e44", "#f08c00", "#1c7ed6", "#9c36b5", "#0c8599", "#f8f9fa"],
	},
};

function applyTheme(cfg) {
	const name = cfg?.theme || "default";
	const preset = THEMES[name] || THEMES.default;
	const bg = name === "custom" ? (cfg.bg || preset.bg) : preset.bg;
	const fg = name === "custom" ? (cfg.fg || preset.fg) : preset.fg;
	const cursor = name === "custom" ? (cfg.cursor || preset.cursor) : preset.cursor;
	const colors = preset.colors;
	const root = document.documentElement.style;
	root.setProperty("--term-bg", bg);
	root.setProperty("--term-fg", fg);
	root.setProperty("--term-cursor", cursor);
	for (let i = 0; i < 16; i++) {
		root.setProperty(`--term-color-${i}`, colors[i]);
	}
	root.colorScheme = preset.light ? "light" : "dark";
	document.documentElement.style.background = bg;
	document.body.style.background = bg;
	for (const tab of tabs) {
		const s = tab.term.element.style;
		s.setProperty("--term-bg", bg);
		s.setProperty("--term-fg", fg);
		s.setProperty("--term-cursor", cursor);
		for (let i = 0; i < 16; i++) {
			s.setProperty(`--term-color-${i}`, colors[i]);
		}
	}
}

// MARK: - Multi-Tab Terminal Manager

const FONT_MIN = 8;
const FONT_MAX = 32;
const FONT_DEFAULT = 14;
const FONT_KEY = "lios.fontSize";

function loadFontSize() {
	try {
		const v = Number(localStorage.getItem(FONT_KEY));
		if (Number.isFinite(v) && v >= FONT_MIN && v <= FONT_MAX) return v;
	} catch {}
	return FONT_DEFAULT;
}

let currentFontSize = loadFontSize();
let bootSettings = null;
let tabSeq = 1;
const tabs = [];
let activeTabId = null;

function activeTab() {
	return tabs.find((t) => t.id === activeTabId) || tabs[0];
}

function attachTouchHandlers(el) {
	let pinchStartDist = 0;
	let pinchStartFont = currentFontSize;
	let pinching = false;
	const touchDist = (t1, t2) => Math.hypot(t2.clientX - t1.clientX, t2.clientY - t1.clientY);

	el.addEventListener("touchstart", (e) => {
		if (e.touches.length === 2) {
			pinching = true;
			pinchStartDist = touchDist(e.touches[0], e.touches[1]);
			pinchStartFont = currentFontSize;
		}
	}, { passive: true });

	el.addEventListener("touchmove", (e) => {
		if (!pinching || e.touches.length !== 2 || pinchStartDist <= 0) return;
		e.preventDefault();
		const dist = touchDist(e.touches[0], e.touches[1]);
		const next = Math.round(pinchStartFont * (dist / pinchStartDist));
		if (next !== currentFontSize) applyFontSize(next, true);
	}, { passive: false });

	const endPinch = (e) => { if (e.touches.length < 2) pinching = false; };
	el.addEventListener("touchend", endPinch, { passive: true });
	el.addEventListener("touchcancel", endPinch, { passive: true });

	const selectWordAtPoint = (x, y) => {
		if (typeof document.caretRangeFromPoint !== "function") return;
		const caret = document.caretRangeFromPoint(x, y);
		if (!caret || !caret.startContainer) return;
		const node = caret.startContainer;
		if (node.nodeType === Node.TEXT_NODE) {
			const text = node.textContent || "";
			let start = caret.startOffset;
			let end = caret.startOffset;
			while (start > 0 && /\S/.test(text[start - 1])) start--;
			while (end < text.length && /\S/.test(text[end])) end++;
			if (end > start) {
				const r = document.createRange();
				r.setStart(node, start);
				r.setEnd(node, end);
				const sel = window.getSelection();
				sel?.removeAllRanges();
				sel?.addRange(r);
				return;
			}
		}
		const sel = window.getSelection();
		sel?.removeAllRanges();
		sel?.addRange(caret);
	};

	let lpTimer = null;
	let lpX = 0;
	let lpY = 0;
	el.addEventListener("touchstart", (e) => {
		clearTimeout(lpTimer);
		if (e.touches.length === 1) {
			lpX = e.touches[0].clientX;
			lpY = e.touches[0].clientY;
			lpTimer = setTimeout(() => selectWordAtPoint(lpX, lpY), 280);
		}
	}, { passive: true });
	el.addEventListener("touchmove", (e) => {
		if (!lpTimer || e.touches.length !== 1) {
			clearTimeout(lpTimer);
			lpTimer = null;
			return;
		}
		if (Math.hypot(e.touches[0].clientX - lpX, e.touches[0].clientY - lpY) > 10) {
			clearTimeout(lpTimer);
			lpTimer = null;
		}
	}, { passive: true });
	const clearLp = () => { clearTimeout(lpTimer); lpTimer = null; };
	el.addEventListener("touchend", clearLp, { passive: true });
	el.addEventListener("touchcancel", clearLp, { passive: true });
}

function renderTabs() {
	tabsEl.innerHTML = "";
	tabsEl.classList.toggle("visible", tabs.length > 1);
	for (const tab of tabs) {
		const pill = document.createElement("div");
		pill.className = "tab-pill" + (tab.id === activeTabId ? " active" : "");
		const title = document.createElement("span");
		title.textContent = tab.label;
		pill.appendChild(title);
		if (tabs.length > 1 && !tab.isBoot) {
			const closeBtn = document.createElement("span");
			closeBtn.className = "tab-close";
			closeBtn.textContent = "×";
			closeBtn.addEventListener("click", (e) => {
				e.stopPropagation();
				closeTab(tab.id);
			});
			pill.appendChild(closeBtn);
		}
		pill.addEventListener("click", () => switchTab(tab.id));
		tabsEl.appendChild(pill);
	}
}

function switchTab(id) {
	activeTabId = id;
	for (const tab of tabs) {
		tab.pane.classList.toggle("active", tab.id === id);
	}
	renderTabs();
	const current = activeTab();
	if (current) {
		requestAnimationFrame(() => {
			try {
				current.term.fit();
				current.term.element.scrollTop = current.term.element.scrollHeight;
				current.term.focus();
			} catch {}
		});
	}
}

function closeTab(id) {
	const idx = tabs.findIndex((t) => t.id === id);
	if (idx === -1 || tabs.length <= 1) return;
	const [removed] = tabs.splice(idx, 1);
	try { removed.pty?.close?.(); } catch {}
	removed.pane.remove();
	if (activeTabId === id) {
		const next = tabs[Math.max(0, idx - 1)];
		switchTab(next.id);
	} else {
		renderTabs();
	}
}

function createTabTerm({ isBoot = false, label }) {
	const id = tabSeq++;
	const pane = document.createElement("div");
	pane.className = "term-pane";
	const tab = { id, label, pane, term: null, pty: null, isBoot };
	const term = new WTerm(document.createElement("div"), {
		wasmUrl: "../vendor/wterm/wterm.wasm",
		renderer: "dom",
		autoResize: true,
		onData: (data) => {
			if (tab.isBoot) state.vm?.write(data);
			else tab.pty?.write(data);
		},
		onResize: (cols, rows) => {
			if (tab.isBoot) state.vm?.resize(cols, rows);
			else tab.pty?.resize(cols, rows);
		},
	});
	tab.term = term;
	pane.appendChild(term.element);
	termContainer.appendChild(pane);
	attachTouchHandlers(term.element);
	tabs.push(tab);
	return tab;
}

const primaryTab = createTabTerm({ isBoot: true, label: "Shell 1" });
activeTabId = primaryTab.id;
primaryTab.pane.classList.add("active");
renderTabs();

function applyFontSize(px, refit = true, persist = true) {
	const clamped = Math.max(FONT_MIN, Math.min(FONT_MAX, Math.round(px)));
	currentFontSize = clamped;
	for (const tab of tabs) {
		tab.term.element.style.setProperty("--term-font-size", `${clamped}px`);
		tab.term.element.style.setProperty("--term-row-height", `${Math.ceil(clamped * 1.25)}px`);
	}
	if (persist) {
		try { localStorage.setItem(FONT_KEY, String(clamped)); } catch {}
		try { bridge.post({ t: "font.save", size: clamped }); } catch {}
	}
	if (refit) {
		const cur = activeTab();
		if (cur) {
			try {
				cur.term.fit();
				cur.term.element.scrollTop = cur.term.element.scrollHeight;
			} catch {}
			requestAnimationFrame(() => {
				try {
					cur.term.fit();
					cur.term.element.scrollTop = cur.term.element.scrollHeight;
				} catch {}
			});
		}
	}
	return clamped;
}

applyFontSize(currentFontSize, false, false);

async function spawnNewTab() {
	if (!state.vm) return;
	const tab = createTabTerm({ isBoot: false, label: `Shell ${tabs.length + 1}` });
	await tab.term.init();
	applyFontSize(currentFontSize, false, false);
	if (bootSettings) {
		applyTheme({
			theme: bootSettings.theme,
			bg: bootSettings.customBg,
			fg: bootSettings.customFg,
			cursor: bootSettings.customCursor,
		});
	}
	switchTab(tab.id);
	try {
		const cols = tab.term.cols || 80;
		const rows = tab.term.rows || 24;
		const pty = await state.vm.spawn(undefined, undefined, {
			user: bootSettings?.accountUser || "root",
			cols,
			rows,
		});
		tab.pty = pty;
		(async () => {
			const reader = pty.output.getReader();
			try {
				while (true) {
					const { value, done } = await reader.read();
					if (done) break;
					if (value) tab.term.write(value);
				}
			} catch {} finally {
				if (tabs.includes(tab) && tabs.length > 1) closeTab(tab.id);
			}
		})();
	} catch (e) {
		tab.term.write(`\r\n\x1b[31mlios: spawn failed: ${e?.message ?? e}\x1b[0m\r\n`);
	}
}

// MARK: - Port Forwarding (Guest TCP <-> Host NWListener)

const fwdSockets = new Map();

bridge.on("fwd", async (msg) => {
	const { t, connId } = msg;
	if (t === "fwd.open") {
		if (!state.vm) {
			bridge.post({ t: "fwd.close", connId });
			return;
		}
		try {
			const socket = await state.vm.connect(msg.port);
			const writer = socket.writable.getWriter();
			fwdSockets.set(connId, { socket, writer });
			const reader = socket.readable.getReader();
			(async () => {
				try {
					while (true) {
						const { value, done } = await reader.read();
						if (done) break;
						if (value && value.byteLength > 0) {
							bridge.post({ t: "fwd.data", connId, b: toB64(value) });
						}
					}
				} catch {} finally {
					fwdSockets.delete(connId);
					bridge.post({ t: "fwd.close", connId });
				}
			})();
		} catch {
			bridge.post({ t: "fwd.close", connId });
		}
	} else if (t === "fwd.data") {
		const entry = fwdSockets.get(connId);
		if (!entry) return;
		try {
			await entry.writer.write(fromB64(msg.b));
		} catch {
			fwdSockets.delete(connId);
			try { await entry.socket.close(); } catch {}
		}
	} else if (t === "fwd.close") {
		const entry = fwdSockets.get(connId);
		if (!entry) return;
		fwdSockets.delete(connId);
		try { await entry.socket.close(); } catch {}
	}
});

// MARK: - State & Boot

const state = {
	error: null,
	support: null,
	booted: false,
	exiting: null,
	vm: null,
	disk: null,
	console: console_.text,
};

const write = (s) => {
	primaryTab.term.write(s);
	keep(s);
};

function progress(stage) {
	bootEl.textContent = typeof stage === "string" ? stage : (stage.stage ?? "");
	bridge.event("progress", stage);
}

function fail(e) {
	state.error = e?.message ?? String(e);
	write(`\r\n\x1b[31mlios: ${state.error}\x1b[0m\r\n`);
	bridge.event("error", state.error);
	state.vm?.stop?.();
}

let flushInFlight = null;
function syncAndFlush() {
	if (flushInFlight) return flushInFlight;
	const work = (async () => {
		try {
			if (state.vm && !state.exiting) await state.vm.sync({ timeout: 2500 });
		} catch {}
		try {
			await state.disk?.flush?.();
		} catch {}
	})().finally(() => {
		if (flushInFlight === work) flushInFlight = null;
	});
	flushInFlight = work;
	return work;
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
	bootSettings = settings;
	applyTheme({
		theme: settings.theme,
		bg: settings.customBg,
		fg: settings.customFg,
		cursor: settings.customCursor,
	});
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
	await primaryTab.term.init();
	if (Number.isFinite(settings.fontSize) && settings.fontSize >= FONT_MIN && settings.fontSize <= FONT_MAX) {
		currentFontSize = settings.fontSize;
		try { localStorage.setItem(FONT_KEY, String(currentFontSize)); } catch {}
	}
	applyFontSize(currentFontSize, true, false);
	const kernel = await loadKernelModule("../sdk/unkernel.wasm", { onProgress: (p) => progress(p) });
	bootEl.classList.add("gone");

	let disk = null;
	try {
		disk = await openNativeDisk(bridge, bundledBoot(kernel), "data.img", settings.diskMaxBytes ?? 0);
	} catch (e) {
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
		display: desiredDisplaySize,
		onDisplay: (mode) => {
			guiDisplayMode = mode;
			if (mode) {
				guiEmpty?.classList.add("hidden");
				if (!guiVisible) openGui();
				desktopWM.focusWindow("display");
			} else {
				guiLastSeq = -1;
				guiEmpty?.classList.remove("hidden");
			}
		},
		onDiskError: (index, e) => bridge.log(`disk ${index}: ${errorText(e)}`),
		onProgress: progress,
	});
	state.vm = vm;
	state.disk = disk;

	try {
		await vm.mount("/mnt/ios", createHostFs(bridge));
	} catch (e) {
		bridge.log(`mount /mnt/ios: ${e?.message ?? e}`);
	}

	try {
		await vm.addCommand("gui", async (ctx) => {
			const sub = (ctx.args[0] || "open").toLowerCase();
			const enc = new TextEncoder();
			const out = async (text) => {
				const w = ctx.stdout.getWriter();
				try { await w.write(enc.encode(text)); } finally { w.releaseLock(); }
			};
			if (sub === "close" || sub === "hide" || sub === "off") {
				closeGui();
				await out("gui: hidden\n");
				return 0;
			}
			if (sub === "status") {
				const modeStr = guiDisplayMode ? `${guiDisplayMode.width}x${guiDisplayMode.height}` : "inactive";
				await out(`gui: ${guiVisible ? "open" : "closed"}, fb=${modeStr}\n`);
				return 0;
			}
			openGui();
			await out("gui: opened (tap Shell button to return)\n");
			return 0;
		});
	} catch (e) {
		bridge.log(`addCommand gui: ${e?.message ?? e}`);
	}

	const flushTimer = setInterval(() => { syncAndFlush(); }, 5000);
	let portScanInFlight = false;
	const portScanTimer = setInterval(async () => {
		if (!state.booted || state.exiting || portScanInFlight) return;
		portScanInFlight = true;
		try {
			const ports = await globalThis.__lios.listeningPorts();
			bridge.post({ t: "fwd.sync", ports });
		} catch {} finally {
			portScanInFlight = false;
		}
	}, 2500);
	window.addEventListener("pagehide", () => { syncAndFlush(); });
	document.addEventListener("visibilitychange", () => { if (document.hidden) syncAndFlush(); });
	bridge.event("booted", { memMiB: settings.memMiB, stderr: null });
	let bootSetupDone = false;
	let consoleReady = false;
	let bootSetupBuf = "";
	const revealTerminal = () => {
		if (consoleReady) return;
		consoleReady = true;
		state.booted = true;
		bridge.event("ready", {});
	};
	const revealFallbackTimer = setTimeout(revealTerminal, 8000);
	vm.onOutput((bytes) => {
		if (consoleReady) primaryTab.term.write(bytes);
		const chunk = console_.decoder.decode(bytes, { stream: true });
		keep(chunk);
		state.console = console_.text;
		if (!bootSetupDone) {
			bootSetupBuf = (bootSetupBuf + chunk).slice(-1024);
			const clean = bootSetupBuf.replace(/\x1b\[[0-9;?]*[a-zA-Z]|\x1b\][^\x07\x1b]*(?:\x07|\x1b\\)/g, "");
			if (/(?:~#|:\/#|#|\$|⇒)\s*$/.test(clean)) {
				bootSetupDone = true;
				const esc = (s) => "'" + String(s).replace(/'/g, "'\\''") + "'";
				const chip = esc(settings.chipName || "Apple Silicon");
				const cpuCount = Math.max(1, Number(settings.cpus) || 1);
				const sysScript =
					`hostname iphone 2>/dev/null; ` +
					`printf 'iphone\\n' > /etc/hostname 2>/dev/null; ` +
					`grep -qE '(^|[[:space:]])iphone([[:space:]]|$)' /etc/hosts 2>/dev/null || printf '127.0.0.1 localhost iphone\\n::1 localhost iphone\\n' >> /etc/hosts 2>/dev/null; ` +
					`{ i=0; while [ "$i" -lt ${cpuCount} ]; do ` +
					`printf 'processor\\t: %s\\nmodel name\\t: %s\\nHardware\\t: %s\\nBogoMIPS\\t: 48.00\\nFeatures\\t: fp asimd evtstrm aes pmull sha1 sha2 crc32\\nCPU implementer\\t: 0x61\\nCPU architecture: 8\\n\\n' "$i" ${chip} ${chip}; ` +
					`i=$((i+1)); done; } > /etc/lios-cpuinfo 2>/dev/null; ` +
					`dmesg -n 1 2>/dev/null; printf '1 4 1 7\n' > /proc/sys/kernel/printk 2>/dev/null || true; `;
				let userScript = "";
				let switchCmd = "";
				if (settings.accountUser) {
					const u = esc(settings.accountUser);
					const p = esc(settings.accountUser + ":" + (settings.accountPass ?? ""));
					const sudoLine = esc(`${settings.accountUser} ALL=(ALL:ALL) ALL`);
					const doasLine = esc(`permit ${settings.accountUser}`);
					const sudoFile = esc(`/etc/sudoers.d/kw-${settings.accountUser}`);
					const doasFile = esc(`/etc/doas.d/kw-${settings.accountUser}.conf`);
					userScript =
						`SH="/bin/bash"; [ -x "$SH" ] || SH="/bin/sh"; ` +
						`if ! id -u ${u} >/dev/null 2>&1; then ` +
						`(useradd -m -s "$SH" ${u} 2>/dev/null || adduser -D -s "$SH" ${u} 2>/dev/null); ` +
						`printf '%s\\n' ${p} | chpasswd 2>/dev/null; fi; ` +
						`[ -d /etc/sudoers.d ] && { printf '%s\\n' ${sudoLine} > ${sudoFile}; chmod 440 ${sudoFile}; }; ` +
						`[ -d /etc/doas.d ] && printf '%s\\n' ${doasLine} > ${doasFile}; ` +
						`sync`;
					switchCmd = ` S=""; [ "$(id -u)" != 0 ] && S="sudo -n"; [ "$(id -un)" != ${u} ] && exec $S su - ${u} || exec "$SHELL" -l\n`;
				}
				(async () => {
					try {
						await vm.exec("sh", ["-c", sysScript + userScript], { user: "root" });
						await syncAndFlush();
						if (switchCmd) {
							vm.write(switchCmd);
							await new Promise((r) => setTimeout(r, 350));
						}
					} catch (e) {
						bridge.log(`boot setup: ${e?.message ?? e}`);
					} finally {
						clearTimeout(revealFallbackTimer);
						revealTerminal();
						vm.write("\n");
					}
				})();
			}
		}
	});
	vm.exited.then((r) => {
		clearInterval(flushTimer);
		clearInterval(portScanTimer);
		state.exiting = r;
		disk?.flush?.().catch(() => {});
		bridge.event("exit", { code: r.code, kind: r.kind, reason: r.reason });
	});
	console_.text = "";
}

Object.assign(globalThis, {
	__lios: {
		state,
		boot,
		send(text, focus = true) {
			const cur = activeTab();
			if (cur?.isBoot) state.vm?.write(text);
			else cur?.pty?.write(text);
			if (focus) cur?.term?.focus();
		},
		resize(cols, rows) {
			const cur = activeTab();
			if (cur?.isBoot) state.vm?.resize(cols, rows);
			else cur?.pty?.resize(cols, rows);
		},
		newTab() {
			return spawnNewTab();
		},
		openGui,
		closeGui,
		setTheme(cfg) {
			if (bootSettings && cfg) {
				bootSettings.theme = cfg.theme;
				bootSettings.customBg = cfg.bg;
				bootSettings.customFg = cfg.fg;
				bootSettings.customCursor = cfg.cursor;
			}
			applyTheme(cfg);
		},
		async listeningPorts() {
			if (!state.vm) return [];
			try {
				const res = await state.vm.exec("sh", ["-c", "cat /proc/net/tcp /proc/net/tcp6 2>/dev/null"], { user: "root" });
				const out = typeof res?.stdout === "string" ? res.stdout : new TextDecoder().decode(res?.stdout || new Uint8Array());
				const ports = new Set();
				for (const line of out.split("\n")) {
					const cols = line.trim().split(/\s+/);
					if (cols.length < 4 || cols[3] !== "0A") continue;
					const hexPort = cols[1].split(":")[1];
					const port = parseInt(hexPort, 16);
					if (Number.isFinite(port) && port > 0 && port < 65536) ports.add(port);
				}
				return Array.from(ports).sort((a, b) => a - b);
			} catch {
				return [];
			}
		},
		zoomIn() {
			return applyFontSize(currentFontSize + 2, true);
		},
		zoomOut() {
			return applyFontSize(currentFontSize - 2, true);
		},
		resetZoom() {
			return applyFontSize(FONT_DEFAULT, true);
		},
		copySelection() {
			const cur = activeTab();
			let text = "";
			try {
				text = cur?.term?.getSelectionText?.() || "";
			} catch {}
			if (!text) {
				try {
					text = window.getSelection?.()?.toString() || "";
				} catch {}
			}
			return text;
		},
		async exec(file, args = []) {
			if (!state.vm) throw new Error("not booted");
			return state.vm.exec(file, args);
		},
		sync() {
			return state.vm?.sync();
		},
		flush() {
			return syncAndFlush();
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
	},
	(e) => {
		fail(e);
		bridge.event("failed", { error: state.error });
	},
);
