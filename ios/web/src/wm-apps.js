import { WM_ICONS } from "./wm-icons.js";
// SPDX-License-Identifier: MIT
// Built-in system utility apps for LiOS WM (zero bloat, pure DOM/CSS).

export function createFilesApp(bridge) {
	const root = document.createElement("div");
	root.className = "app-files";
	let currentPath = "/";

	root.innerHTML = `
		<div class="af-toolbar">
			<button class="af-btn" data-act="up" type="button" title="Up">↑</button>
			<div class="af-path">/mnt/ios</div>
			<button class="af-btn" data-act="mkdir" type="button" title="New Folder">+ Dir</button>
			<button class="af-btn" data-act="newfile" type="button" title="New File">+ File</button>
			<button class="af-btn" data-act="refresh" type="button" title="Refresh">↻</button>
		</div>
		<div class="af-list"></div>
		<div class="af-editor hidden">
			<div class="af-editor-bar">
				<span class="af-editor-name"></span>
				<div class="af-editor-actions">
					<button class="af-btn" data-act="save" type="button">Save</button>
					<button class="af-btn" data-act="close-ed" type="button">Close</button>
				</div>
			</div>
			<textarea class="af-textarea" spellcheck="false"></textarea>
		</div>
	`;

	const pathEl = root.querySelector(".af-path");
	const listEl = root.querySelector(".af-list");
	const editorEl = root.querySelector(".af-editor");
	const edNameEl = root.querySelector(".af-editor-name");
	const textareaEl = root.querySelector(".af-textarea");
	let editingPath = null;

	const join = (dir, name) => (dir === "/" ? `/${name}` : `${dir}/${name}`);
	const parentDir = (p) => {
		if (p === "/") return "/";
		const parts = p.split("/").filter(Boolean);
		parts.pop();
		return parts.length ? `/${parts.join("/")}` : "/";
	};

	async function loadDir(path = currentPath) {
		currentPath = path;
		pathEl.textContent = path === "/" ? "/mnt/ios" : `/mnt/ios${path}`;
		listEl.innerHTML = `<div class="af-empty">Loading…</div>`;
		try {
			const r = await bridge.call({ t: "fs.readdir", path });
			const entries = (r.entries || []).sort((a, b) => {
				if (a.type === "dir" && b.type !== "dir") return -1;
				if (a.type !== "dir" && b.type === "dir") return 1;
				return a.name.localeCompare(b.name);
			});
			listEl.innerHTML = "";
			if (!entries.length) {
				listEl.innerHTML = `<div class="af-empty">Empty folder (/mnt/ios${path === "/" ? "" : path})</div>`;
				return;
			}
			for (const entry of entries) {
				const row = document.createElement("div");
				row.className = "af-row";
				const isDir = entry.type === "dir";
				row.innerHTML = `
					<span class="af-icon">${isDir ? WM_ICONS.folder : WM_ICONS.file}</span>
					<span class="af-name"></span>
					<button class="af-del" type="button" title="Delete">×</button>
				`;
				row.querySelector(".af-name").textContent = entry.name;
				row.addEventListener("click", (e) => {
					if (e.target.closest(".af-del")) return;
					const full = join(currentPath, entry.name);
					if (isDir) loadDir(full);
					else openFile(full, entry.name);
				});
				row.querySelector(".af-del").addEventListener("click", async (e) => {
					e.stopPropagation();
					const full = join(currentPath, entry.name);
					if (!confirm(`Delete "${entry.name}"?`)) return;
					try {
						await bridge.call({ t: "fs.remove", path: full, dir: isDir });
						loadDir();
					} catch (err) {
						alert(err?.message || "Delete failed");
					}
				});
				listEl.appendChild(row);
			}
		} catch (e) {
			listEl.innerHTML = `<div class="af-empty">Error: ${e?.message || e}</div>`;
		}
	}

	async function openFile(path, name) {
		try {
			const openRes = await bridge.call({ t: "fs.open", path, read: true, write: false });
			const readRes = await bridge.call({ t: "fs.read", handle: openRes.handle, off: 0, len: 131072 });
			await bridge.call({ t: "fs.close", handle: openRes.handle });
			const bin = atob(readRes.b || "");
			const bytes = new Uint8Array(bin.length);
			for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
			textareaEl.value = new TextDecoder().decode(bytes);
			edNameEl.textContent = name;
			editingPath = path;
			editorEl.classList.remove("hidden");
		} catch (e) {
			alert(e?.message || "Cannot read file");
		}
	}

	async function saveFile() {
		if (!editingPath) return;
		try {
			const bytes = new TextEncoder().encode(textareaEl.value);
			let s = "";
			for (let i = 0; i < bytes.length; i += 0x8000) {
				s += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000));
			}
			const b64 = btoa(s);
			const openRes = await bridge.call({ t: "fs.open", path: editingPath, read: true, write: true, truncate: true });
			await bridge.call({ t: "fs.write", handle: openRes.handle, off: 0, b: b64 });
			await bridge.call({ t: "fs.fsync", handle: openRes.handle });
			await bridge.call({ t: "fs.close", handle: openRes.handle });
			edNameEl.textContent = editingPath.split("/").pop() + " ✓";
		} catch (e) {
			alert(e?.message || "Save failed");
		}
	}

	root.addEventListener("click", async (e) => {
		const btn = e.target.closest("[data-act]");
		if (!btn) return;
		const act = btn.dataset.act;
		if (act === "up") loadDir(parentDir(currentPath));
		else if (act === "refresh") loadDir();
		else if (act === "mkdir") {
			const name = prompt("Folder name:");
			if (!name) return;
			try {
				await bridge.call({ t: "fs.mkdir", path: join(currentPath, name.trim()), mode: 0o755 });
				loadDir();
			} catch (err) { alert(err?.message || "Failed"); }
		} else if (act === "newfile") {
			const name = prompt("File name:");
			if (!name) return;
			try {
				const r = await bridge.call({ t: "fs.create", path: join(currentPath, name.trim()), mode: 0o644 });
				await bridge.call({ t: "fs.close", handle: r.handle });
				loadDir();
			} catch (err) { alert(err?.message || "Failed"); }
		} else if (act === "save") {
			saveFile();
		} else if (act === "close-ed") {
			editorEl.classList.add("hidden");
			editingPath = null;
		}
	});

	loadDir("/");
	return { el: root, refresh: () => loadDir() };
}

export function createWebPreviewApp(getListeningPorts) {
	const root = document.createElement("div");
	root.className = "app-web";
	root.innerHTML = `
		<div class="aw-bar">
			<input class="aw-url" type="text" value="http://127.0.0.1:8080" inputmode="url" autocapitalize="none" spellcheck="false" />
			<button class="af-btn" data-act="go" type="button">Go</button>
			<button class="af-btn" data-act="reload" type="button">↻</button>
		</div>
		<div class="aw-ports"></div>
		<iframe class="aw-frame" src="about:blank" sandbox="allow-scripts allow-same-origin allow-forms allow-popups"></iframe>
	`;

	const urlInput = root.querySelector(".aw-url");
	const portsBar = root.querySelector(".aw-ports");
	const frame = root.querySelector(".aw-frame");

	function navigate(raw) {
		let u = (raw ?? urlInput.value).trim();
		if (!u) return;
		if (/^\d+$/.test(u)) u = `http://127.0.0.1:${u}`;
		else if (!/^https?:\/\//i.test(u)) u = `http://${u}`;
		urlInput.value = u;
		frame.src = u;
	}

	async function refreshPorts() {
		try {
			const ports = (await getListeningPorts?.()) || [];
			portsBar.innerHTML = "";
			if (!ports.length) {
				portsBar.innerHTML = `<span class="aw-hint">No open Linux ports detected yet</span>`;
				return;
			}
			for (const p of ports) {
				const chip = document.createElement("button");
				chip.type = "button";
				chip.className = "aw-chip";
				chip.textContent = `:${p}`;
				chip.addEventListener("click", () => navigate(`http://127.0.0.1:${p}`));
				portsBar.appendChild(chip);
			}
		} catch {}
	}

	urlInput.addEventListener("keydown", (e) => {
		if (e.key === "Enter") navigate();
	});
	root.addEventListener("click", (e) => {
		const btn = e.target.closest("[data-act]");
		if (!btn) return;
		if (btn.dataset.act === "go") navigate();
		else if (btn.dataset.act === "reload") {
			frame.src = frame.src === "about:blank" ? urlInput.value : frame.src;
			refreshPorts();
		}
	});

	refreshPorts();
	const timer = setInterval(refreshPorts, 4000);
	return { el: root, destroy: () => clearInterval(timer), refresh: refreshPorts };
}

export function createMonitorApp(getVm, syncDisk) {
	const root = document.createElement("div");
	root.className = "app-monitor";
	root.innerHTML = `
		<div class="am-grid">
			<div class="am-card"><div class="am-label">Memory</div><div class="am-val" data-k="mem">--</div><div class="am-bar"><span data-b="mem"></span></div></div>
			<div class="am-card"><div class="am-label">Load Avg</div><div class="am-val" data-k="load">--</div></div>
			<div class="am-card"><div class="am-label">Disk (/)</div><div class="am-val" data-k="disk">--</div><div class="am-bar"><span data-b="disk"></span></div></div>
			<div class="am-card"><div class="am-label">Uptime</div><div class="am-val" data-k="up">--</div></div>
		</div>
		<div class="am-actions">
			<button class="af-btn" data-act="refresh" type="button">↻ Refresh</button>
			<button class="af-btn" data-act="sync" type="button">Sync Disk</button>
		</div>
	`;

	const setText = (k, v) => { root.querySelector(`[data-k="${k}"]`).textContent = v; };
	const setBar = (k, pct) => {
		const el = root.querySelector(`[data-b="${k}"]`);
		if (el) el.style.width = `${Math.max(0, Math.min(100, pct))}%`;
	};

	async function poll() {
		const vm = getVm?.();
		if (!vm) return;
		try {
			const res = await vm.exec("sh", ["-c", "free -m 2>/dev/null | awk '/Mem:/{print $2,$3}'; echo '---'; cat /proc/loadavg 2>/dev/null; echo '---'; df -h / 2>/dev/null | awk 'NR==2{print $2,$3,$5}'; echo '---'; cat /proc/uptime 2>/dev/null"], { user: "root" });
			const out = typeof res?.stdout === "string" ? res.stdout : new TextDecoder().decode(res?.stdout || new Uint8Array());
			const parts = out.split("---").map((s) => s.trim());
			if (parts[0]) {
				const [total, used] = parts[0].split(/\s+/).map(Number);
				if (total > 0) {
					setText("mem", `${used} / ${total} MiB`);
					setBar("mem", (used / total) * 100);
				}
			}
			if (parts[1]) {
				setText("load", parts[1].split(/\s+/).slice(0, 3).join(" "));
			}
			if (parts[2]) {
				const [sz, used, pct] = parts[2].split(/\s+/);
				setText("disk", `${used} / ${sz} (${pct})`);
				setBar("disk", parseInt(pct, 10) || 0);
			}
			if (parts[3]) {
				const sec = Math.floor(parseFloat(parts[3].split(/\s+/)[0]) || 0);
				const m = Math.floor(sec / 60);
				const h = Math.floor(m / 60);
				setText("up", h > 0 ? `${h}h ${m % 60}m` : `${m}m ${sec % 60}s`);
			}
		} catch {}
	}

	root.addEventListener("click", async (e) => {
		const act = e.target.closest("[data-act]")?.dataset.act;
		if (act === "refresh") poll();
		else if (act === "sync") {
			await syncDisk?.();
			poll();
		}
	});

	poll();
	const timer = setInterval(poll, 3500);
	return { el: root, destroy: () => clearInterval(timer) };
}

export function createCalculatorApp() {
	const root = document.createElement("div");
	root.className = "app-calc";
	let expr = "";
	let mode = "DEC";

	root.innerHTML = `
		<div class="ac-modes">
			<button class="ac-mode active" data-mode="DEC" type="button">DEC</button>
			<button class="ac-mode" data-mode="HEX" type="button">HEX</button>
			<button class="ac-mode" data-mode="BIN" type="button">BIN</button>
		</div>
		<div class="ac-display">0</div>
		<div class="ac-conv"></div>
		<div class="ac-keys">
			<button class="ac-k fn" data-k="C">C</button>
			<button class="ac-k fn" data-k="BS">⌫</button>
			<button class="ac-k fn" data-k="%">%</button>
			<button class="ac-k op" data-k="/">÷</button>
			<button class="ac-k" data-k="7">7</button>
			<button class="ac-k" data-k="8">8</button>
			<button class="ac-k" data-k="9">9</button>
			<button class="ac-k op" data-k="*">×</button>
			<button class="ac-k" data-k="4">4</button>
			<button class="ac-k" data-k="5">5</button>
			<button class="ac-k" data-k="6">6</button>
			<button class="ac-k op" data-k="-">−</button>
			<button class="ac-k" data-k="1">1</button>
			<button class="ac-k" data-k="2">2</button>
			<button class="ac-k" data-k="3">3</button>
			<button class="ac-k op" data-k="+">+</button>
			<button class="ac-k wide" data-k="0">0</button>
			<button class="ac-k" data-k=".">.</button>
			<button class="ac-k op" data-k="=">=</button>
		</div>
	`;

	const disp = root.querySelector(".ac-display");
	const conv = root.querySelector(".ac-conv");

	function render(val) {
		if (val === undefined) disp.textContent = expr || "0";
		else disp.textContent = String(val);
		const num = Number(disp.textContent);
		if (Number.isFinite(num) && Number.isInteger(num) && Math.abs(num) < 1e12) {
			if (mode === "DEC") conv.textContent = `0x${(num >>> 0).toString(16).toUpperCase()}  ·  0b${(num >>> 0).toString(2)}`;
			else if (mode === "HEX") {
				disp.textContent = `0x${(num >>> 0).toString(16).toUpperCase()}`;
				conv.textContent = `DEC ${num}  ·  BIN ${(num >>> 0).toString(2)}`;
			} else {
				disp.textContent = `0b${(num >>> 0).toString(2)}`;
				conv.textContent = `DEC ${num}  ·  HEX 0x${(num >>> 0).toString(16).toUpperCase()}`;
			}
		} else {
			conv.textContent = "";
		}
	}

	root.addEventListener("click", (e) => {
		const mb = e.target.closest("[data-mode]");
		if (mb) {
			mode = mb.dataset.mode;
			root.querySelectorAll(".ac-mode").forEach((b) => b.classList.toggle("active", b === mb));
			try {
				const r = expr ? Function(`"use strict"; return (${expr})`)() : 0;
				render(r);
			} catch { render(); }
			return;
		}
		const kb = e.target.closest("[data-k]");
		if (!kb) return;
		const k = kb.dataset.k;
		if (k === "C") { expr = ""; render(); }
		else if (k === "BS") { expr = expr.slice(0, -1); render(); }
		else if (k === "=") {
			try {
				const safe = expr.replace(/[^0-9+\-*/.%() ]/g, "");
				const res = Function(`"use strict"; return (${safe || "0"})`)();
				expr = Number.isFinite(res) ? String(Number(res.toFixed(10))) : "";
				render(expr || "Error");
			} catch {
				disp.textContent = "Error";
				expr = "";
			}
		} else {
			expr += k;
			render();
		}
	});

	return { el: root };
}

export function createClockApp() {
	const root = document.createElement("div");
	root.className = "app-clock";
	root.innerHTML = `
		<div class="acl-time">--:--:--</div>
		<div class="acl-date">--</div>
		<div class="acl-section">
			<div class="acl-label">Stopwatch</div>
			<div class="acl-sw">00:00.0</div>
			<div class="acl-btns">
				<button class="af-btn" data-act="sw-toggle" type="button">Start</button>
				<button class="af-btn" data-act="sw-reset" type="button">Reset</button>
			</div>
		</div>
		<div class="acl-section">
			<div class="acl-label">Timer</div>
			<div class="acl-tm">00:00</div>
			<div class="acl-btns">
				<button class="af-btn" data-tm="60" type="button">1m</button>
				<button class="af-btn" data-tm="300" type="button">5m</button>
				<button class="af-btn" data-tm="600" type="button">10m</button>
				<button class="af-btn" data-act="tm-stop" type="button">Stop</button>
			</div>
		</div>
	`;

	const timeEl = root.querySelector(".acl-time");
	const dateEl = root.querySelector(".acl-date");
	const swEl = root.querySelector(".acl-sw");
	const swToggle = root.querySelector('[data-act="sw-toggle"]');
	const tmEl = root.querySelector(".acl-tm");

	let swRunning = false;
	let swStart = 0;
	let swElapsed = 0;
	let tmEnd = 0;

	const tick = () => {
		const now = new Date();
		timeEl.textContent = now.toLocaleTimeString([], { hour: "2-digit", minute: "2-digit", second: "2-digit" });
		dateEl.textContent = now.toLocaleDateString([], { weekday: "short", day: "numeric", month: "short", year: "numeric" });
		const ms = swElapsed + (swRunning ? Date.now() - swStart : 0);
		const tenths = Math.floor(ms / 100) % 10;
		const totalSec = Math.floor(ms / 1000);
		swEl.textContent = `${String(Math.floor(totalSec / 60)).padStart(2, "0")}:${String(totalSec % 60).padStart(2, "0")}.${tenths}`;
		if (tmEnd > 0) {
			const rem = Math.max(0, Math.ceil((tmEnd - Date.now()) / 1000));
			tmEl.textContent = `${String(Math.floor(rem / 60)).padStart(2, "0")}:${String(rem % 60).padStart(2, "0")}`;
			if (rem === 0) tmEnd = 0;
		}
	};
	tick();
	const timer = setInterval(tick, 100);

	root.addEventListener("click", (e) => {
		const tm = e.target.closest("[data-tm]");
		if (tm) {
			tmEnd = Date.now() + Number(tm.dataset.tm) * 1000;
			tick();
			return;
		}
		const act = e.target.closest("[data-act]")?.dataset.act;
		if (act === "sw-toggle") {
			if (swRunning) {
				swElapsed += Date.now() - swStart;
				swRunning = false;
				swToggle.textContent = "Start";
			} else {
				swStart = Date.now();
				swRunning = true;
				swToggle.textContent = "Pause";
			}
		} else if (act === "sw-reset") {
			swRunning = false;
			swElapsed = 0;
			swToggle.textContent = "Start";
			tick();
		} else if (act === "tm-stop") {
			tmEnd = 0;
			tmEl.textContent = "00:00";
		}
	});

	return { el: root, destroy: () => clearInterval(timer) };
}

export function createSettingsApp({ wm, getFontSize, setFontSize, onSyncDisk }) {
	const root = document.createElement("div");
	root.className = "app-settings";
	root.innerHTML = `
		<div class="as-hero">
			<div class="as-hero-icon">${WM_ICONS.settings}</div>
			<div>
				<div class="as-hero-title">LiOS Settings</div>
				<div class="as-hero-sub">macOS × iOS OLED Environment</div>
			</div>
		</div>

		<div class="as-section-label">Appearance</div>
		<div class="as-group">
			<div class="as-cell">
				<span class="as-cell-lbl">Theme</span>
				<div class="as-seg" id="as-theme-seg">
					<button class="as-seg-btn" data-theme="oled" type="button">OLED</button>
					<button class="as-seg-btn" data-theme="dark" type="button">Dark</button>
					<button class="as-seg-btn" data-theme="light" type="button">Light</button>
				</div>
			</div>
			<div class="as-cell as-cell-col">
				<span class="as-cell-lbl">Accent Color</span>
				<div class="as-acc-row" id="as-acc-row"></div>
			</div>
			<div class="as-cell">
				<span class="as-cell-lbl">Glass Blur</span>
				<button class="as-switch" id="as-blur-sw" data-act="toggle-blur" type="button" aria-label="Toggle blur"><span></span></button>
			</div>
			<div class="as-cell">
				<span class="as-cell-lbl">Dock App Labels</span>
				<button class="as-switch" id="as-docklbl-sw" data-act="toggle-docklbl" type="button" aria-label="Toggle dock labels"><span></span></button>
			</div>
			<div class="as-cell">
				<span class="as-cell-lbl">Desktop Icon Size</span>
				<div class="as-seg" id="as-iconsz-seg">
					<button class="as-seg-btn" data-iconsz="sm" type="button">S</button>
					<button class="as-seg-btn" data-iconsz="md" type="button">M</button>
					<button class="as-seg-btn" data-iconsz="lg" type="button">L</button>
				</div>
			</div>
		</div>

		<div class="as-section-label">Wallpaper</div>
		<div class="as-group as-pad">
			<div class="as-wp-grid" id="as-wp-grid"></div>
			<div class="as-row" style="margin-top:10px">
				<label class="af-btn as-upload-btn">Upload Image<input id="as-wp-file" type="file" accept="image/*" hidden /></label>
				<button class="af-btn" data-act="wp-url" type="button">Custom URL / Color</button>
			</div>
		</div>

		<div class="as-section-label">Terminal</div>
		<div class="as-group">
			<div class="as-cell">
				<span class="as-cell-lbl">Font Size</span>
				<div class="as-stepper">
					<button class="af-btn" data-font="-1" type="button">−</button>
					<span class="as-val" id="as-font-val">${getFontSize()}px</span>
					<button class="af-btn" data-font="1" type="button">+</button>
				</div>
			</div>
			<div class="as-cell">
				<span class="as-cell-lbl">Quick Presets</span>
				<div class="as-seg">
					<button class="as-seg-btn" data-font-set="12" type="button">12</button>
					<button class="as-seg-btn" data-font-set="14" type="button">14</button>
					<button class="as-seg-btn" data-font-set="16" type="button">16</button>
					<button class="as-seg-btn" data-font-set="18" type="button">18</button>
				</div>
			</div>
		</div>

		<div class="as-section-label">System</div>
		<div class="as-group">
			<div class="as-cell">
				<span class="as-cell-lbl">Linux Disk</span>
				<button class="af-btn" data-act="sync-disk" type="button">Sync Disk</button>
			</div>
			<div class="as-cell">
				<span class="as-cell-lbl">WM Preferences</span>
				<button class="af-btn as-danger" data-act="reset-prefs" type="button">Reset Default</button>
			</div>
		</div>
	`;

	const fontVal = root.querySelector("#as-font-val");
	const blurSw = root.querySelector("#as-blur-sw");
	const dockLblSw = root.querySelector("#as-docklbl-sw");
	const accRow = root.querySelector("#as-acc-row");
	const wpGrid = root.querySelector("#as-wp-grid");
	const wpFile = root.querySelector("#as-wp-file");

	function syncUI() {
		const curTheme = wm.getTheme?.() || "oled";
		root.querySelectorAll("[data-theme]").forEach((b) => b.classList.toggle("active", b.dataset.theme === curTheme));
		const curSz = wm.getIconSize?.() || "md";
		root.querySelectorAll("[data-iconsz]").forEach((b) => b.classList.toggle("active", b.dataset.iconsz === curSz));
		blurSw?.classList.toggle("on", wm.isBlurEnabled ? wm.isBlurEnabled() : true);
		dockLblSw?.classList.toggle("on", wm.getDockLabels ? wm.getDockLabels() : true);
		fontVal.textContent = `${getFontSize()}px`;
		renderAccents();
		renderWallpapers();
	}

	function renderAccents() {
		if (!accRow || !wm.accents) return;
		const cur = (wm.getAccent?.() || "").toLowerCase();
		accRow.innerHTML = "";
		for (const a of wm.accents) {
			const btn = document.createElement("button");
			btn.type = "button";
			btn.className = "as-acc-dot" + (cur === a.hex.toLowerCase() ? " active" : "");
			btn.style.background = a.hex;
			btn.title = a.label;
			btn.addEventListener("click", () => {
				wm.setAccent(a.hex);
				syncUI();
			});
			accRow.appendChild(btn);
		}
	}

	function renderWallpapers() {
		if (!wpGrid || !wm.wallpapers) return;
		const cur = wm.getWallpaper?.();
		wpGrid.innerHTML = "";
		for (const wp of wm.wallpapers) {
			const btn = document.createElement("button");
			btn.type = "button";
			btn.className = "as-wp-card" + (cur?.type === "preset" && cur?.value === wp.id ? " active" : "");
			btn.innerHTML = `<span class="as-wp-preview"></span><span class="as-wp-name">${wp.label}</span>`;
			btn.querySelector(".as-wp-preview").style.background = wp.css;
			btn.addEventListener("click", () => {
				wm.setWallpaper({ type: "preset", value: wp.id });
				renderWallpapers();
			});
			wpGrid.appendChild(btn);
		}
	}

	wpFile?.addEventListener("change", () => {
		const file = wpFile.files?.[0];
		if (!file) return;
		const reader = new FileReader();
		reader.onload = () => {
			if (typeof reader.result === "string") {
				wm.setWallpaper({ type: "custom", value: reader.result });
				renderWallpapers();
			}
		};
		reader.readAsDataURL(file);
	});

	root.addEventListener("click", async (e) => {
		const tb = e.target.closest("[data-theme]");
		if (tb) { wm.setTheme(tb.dataset.theme); syncUI(); return; }
		const sb = e.target.closest("[data-iconsz]");
		if (sb) { wm.setIconSize(sb.dataset.iconsz); syncUI(); return; }
		const fb = e.target.closest("[data-font]");
		if (fb) { setFontSize(getFontSize() + Number(fb.dataset.font)); syncUI(); return; }
		const fpb = e.target.closest("[data-font-set]");
		if (fpb) { setFontSize(Number(fpb.dataset.fontSet)); syncUI(); return; }
		const act = e.target.closest("[data-act]")?.dataset.act;
		if (act === "toggle-blur") { wm.toggleBlur(); syncUI(); }
		else if (act === "toggle-docklbl") { wm.toggleDockLabels(); syncUI(); }
		else if (act === "wp-url") {
			const val = prompt("Image URL or CSS color/gradient:");
			if (val && val.trim()) { wm.setWallpaper({ type: "custom", value: val.trim() }); renderWallpapers(); }
		} else if (act === "sync-disk") {
			const btn = e.target.closest("[data-act]");
			btn.textContent = "Syncing…";
			try { await onSyncDisk?.(); btn.textContent = "Synced ✓"; } catch { btn.textContent = "Error"; }
			setTimeout(() => { btn.textContent = "Sync Disk"; }, 1200);
		} else if (act === "reset-prefs") {
			if (confirm("Reset WM theme, accent, wallpaper and layout?")) {
				wm.resetPrefs();
				syncUI();
			}
		}
	});

	syncUI();
	return { el: root };
}
