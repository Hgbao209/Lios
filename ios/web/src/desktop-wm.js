import { WM_ICONS } from "./wm-icons.js";
// SPDX-License-Identifier: MIT
// LiOS WM: macOS-inspired design philosophy optimized for mobile OLED & touch.
// Features: Menu Bar, traffic-light window chrome with enlarged touch targets,
// smart portrait/landscape split snap, floating glass dock, and compact `+` app menu.

const THEME_KEY = "lios.wmTheme";
const BLUR_KEY = "lios.wmBlur";
const BG_KEY = "lios.wmBg";
const ACCENT_KEY = "lios.wmAccent";
const DOCK_LBL_KEY = "lios.wmDockLabels";
const ICON_SZ_KEY = "lios.wmIconSize";

export const WM_ACCENTS = [
	{ id: "blue", label: "Blue", hex: "#0a84ff" },
	{ id: "indigo", label: "Indigo", hex: "#5e5ce6" },
	{ id: "purple", label: "Purple", hex: "#bf5af2" },
	{ id: "emerald", label: "Emerald", hex: "#30d158" },
	{ id: "orange", label: "Orange", hex: "#ff9f0a" },
	{ id: "rose", label: "Rose", hex: "#ff375f" },
];

export const WM_WALLPAPERS = [
	{ id: "oled", label: "OLED", css: "#000000" },
	{ id: "midnight", label: "Midnight", css: "radial-gradient(circle at 20% 15%, #1d3557 0%, #0d1321 52%, #05070c 100%)" },
	{ id: "aurora", label: "Aurora", css: "radial-gradient(circle at 18% 12%, #0f766e 0%, transparent 45%), radial-gradient(circle at 82% 28%, #1d4ed8 0%, transparent 50%), radial-gradient(circle at 50% 90%, #312e81 0%, #05080f 65%)" },
	{ id: "sunset", label: "Sunset", css: "radial-gradient(circle at 15% 85%, #9a3412 0%, transparent 48%), radial-gradient(circle at 80% 15%, #6b21a8 0%, transparent 48%), #0a080d" },
	{ id: "slate", label: "Graphite", css: "linear-gradient(160deg, #27272a 0%, #18181b 52%, #09090b 100%)" },
	{ id: "silver", label: "Frost", css: "linear-gradient(155deg, #e2e8f0 0%, #f1f5f9 55%, #cbd5e1 100%)" },
];

export function createDesktopWM({
	root,
	onExit,
	onOpenKeyboard,
	displayContent,
	apps,
	onSyncDisk,
	getFontSize,
	setFontSize,
}) {
	let theme = "oled";
	let blurEnabled = true;
	let wallpaper = { type: "preset", value: "midnight" };
	let accent = "#0a84ff";
	let dockLabels = true;
	let iconSize = "md";
	try {
		const saved = localStorage.getItem(THEME_KEY);
		if (saved === "oled" || saved === "dark" || saved === "light") theme = saved;
		const b = localStorage.getItem(BLUR_KEY);
		if (b === "0") blurEnabled = false;
		const bgRaw = localStorage.getItem(BG_KEY);
		const acc = localStorage.getItem(ACCENT_KEY);
		if (acc && /^#[0-9a-f]{6}$/i.test(acc)) accent = acc;
		const dl = localStorage.getItem(DOCK_LBL_KEY);
		if (dl === "0") dockLabels = false;
		const isz = localStorage.getItem(ICON_SZ_KEY);
		if (isz === "sm" || isz === "md" || isz === "lg") iconSize = isz;
		if (bgRaw) {
			const parsed = JSON.parse(bgRaw);
			if (parsed && (parsed.type === "preset" || parsed.type === "custom") && typeof parsed.value === "string") {
				wallpaper = parsed;
			}
		}
	} catch {}

	let visible = false;
	let rotated = false;
	let winSeq = 1;
	let zSeq = 1;
	const windows = new Map();
	let activeId = null;
	let menuOpen = false;

	root.dataset.wmTheme = theme;
	root.classList.toggle("wm-no-blur", !blurEnabled);
	root.style.setProperty("--wm-accent", accent);
	root.classList.toggle("wm-no-dock-labels", !dockLabels);
	root.dataset.wmIconSize = iconSize;
	root.innerHTML = `
		<div class="dwm-topbar">
			<div class="dwm-topbar-left">
				<span class="dwm-clock" id="dwm-clock">--:--</span>
				<span class="dwm-active-title" id="dwm-active-title">LiOS</span>
			</div>
			<div class="dwm-topbar-right">
				<button class="dwm-top-btn dwm-cc-btn" id="dwm-cc-btn" type="button" title="Control Center">${WM_ICONS.sliders}</button>
				<button class="dwm-top-btn dwm-exit-btn" id="dwm-exit-btn" type="button">${WM_ICONS.chevronLeft}<span>Shell</span></button>
			</div>
		</div>
		<div class="dwm-cc-backdrop hidden" id="dwm-cc-backdrop"></div>
		<div class="dwm-cc hidden" id="dwm-cc">
			<div class="dwm-cc-header">
				<span>Control Center</span>
				<span class="dwm-cc-sub">LiOS</span>
			</div>
			<div class="dwm-cc-grid">
				<button class="dwm-cc-tile" id="dwm-rotate-btn" type="button">
					<span class="dwm-cc-ico">${WM_ICONS.rotate}</span>
					<span>Rotate</span>
				</button>
				<button class="dwm-cc-tile active" id="dwm-blur-btn" type="button">
					<span class="dwm-cc-ico">${WM_ICONS.blur}</span>
					<span>Glass</span>
				</button>
				<button class="dwm-cc-tile" id="dwm-kbd-btn" type="button">
					<span class="dwm-cc-ico">${WM_ICONS.keyboard}</span>
					<span>Keyboard</span>
				</button>
				<button class="dwm-cc-tile" id="dwm-sync-btn" type="button">
					<span class="dwm-cc-ico">${WM_ICONS.refresh}</span>
					<span>Sync Disk</span>
				</button>
			</div>
			<div class="dwm-cc-card">
				<div class="dwm-cc-label">Appearance</div>
				<div class="dwm-cc-seg">
					<button class="dwm-cc-seg-btn" data-cc-theme="oled" type="button">OLED</button>
					<button class="dwm-cc-seg-btn" data-cc-theme="dark" type="button">Dark</button>
					<button class="dwm-cc-seg-btn" data-cc-theme="light" type="button">Light</button>
				</div>
			</div>
			<div class="dwm-cc-card">
				<div class="dwm-cc-label">Accent</div>
				<div class="dwm-wp-strip" id="dwm-cc-acc"></div>
			</div>
			<div class="dwm-cc-card">
				<div class="dwm-cc-label">Wallpaper</div>
				<div class="dwm-wp-strip" id="dwm-cc-wp"></div>
			</div>
			<div class="dwm-cc-card dwm-cc-font-row">
				<span class="dwm-cc-label" style="margin:0">Terminal Font</span>
				<div class="dwm-cc-stepper">
					<button class="dwm-cc-step" data-cc-font="-1" type="button">−</button>
					<span class="dwm-cc-font-val" id="dwm-cc-font-val">${getFontSize ? getFontSize() : 14}px</span>
					<button class="dwm-cc-step" data-cc-font="1" type="button">+</button>
				</div>
			</div>
		</div>
		<div class="dwm-workspace" id="dwm-workspace">
			<div class="dwm-desktop" id="dwm-desktop"></div>
			<div class="dwm-snap-preview" id="dwm-snap-preview"></div>
		</div>
		<div class="dwm-menu hidden" id="dwm-menu"></div>
		<div class="dwm-dock-wrap">
			<div class="dwm-dock" id="dwm-dock"></div>
			<button class="dwm-home-bar" id="dwm-home-bar" type="button" aria-label="Go to Desktop"><span></span></button>
		</div>
	`;

	const workspace = root.querySelector("#dwm-workspace");
	const desktopGrid = root.querySelector("#dwm-desktop");
	const snapPreview = root.querySelector("#dwm-snap-preview");
	const dock = root.querySelector("#dwm-dock");
	const menu = root.querySelector("#dwm-menu");
	const activeTitleEl = root.querySelector("#dwm-active-title");
	const rotateBtn = root.querySelector("#dwm-rotate-btn");
	const blurBtn = root.querySelector("#dwm-blur-btn");
	const kbdBtn = root.querySelector("#dwm-kbd-btn");
	const syncBtn = root.querySelector("#dwm-sync-btn");
	const ccBtn = root.querySelector("#dwm-cc-btn");
	const ccPanel = root.querySelector("#dwm-cc");
	const ccBackdrop = root.querySelector("#dwm-cc-backdrop");
	const ccFontVal = root.querySelector("#dwm-cc-font-val");
	const homeBar = root.querySelector("#dwm-home-bar");
	const clockEl = root.querySelector("#dwm-clock");
	const exitBtn = root.querySelector("#dwm-exit-btn");
	let ccOpen = false;

	const ccAccStrip = root.querySelector("#dwm-cc-acc");
	const ccWpStrip = root.querySelector("#dwm-cc-wp");
	function renderCCAccents() {
		if (!ccAccStrip) return;
		ccAccStrip.innerHTML = "";
		for (const a of WM_ACCENTS) {
			const sw = document.createElement("button");
			sw.type = "button";
			sw.className = "dwm-wp-dot" + (accent.toLowerCase() === a.hex.toLowerCase() ? " active" : "");
			sw.style.background = a.hex;
			sw.title = a.label;
			sw.addEventListener("click", () => setAccent(a.hex));
			ccAccStrip.appendChild(sw);
		}
	}
	function renderCCWallpapers() {
		if (!ccWpStrip) return;
		ccWpStrip.innerHTML = "";
		for (const wp of WM_WALLPAPERS) {
			const sw = document.createElement("button");
			sw.type = "button";
			sw.className = "dwm-wp-dot" + (wallpaper.type === "preset" && wallpaper.value === wp.id ? " active" : "");
			sw.style.background = wp.css;
			sw.title = wp.label;
			sw.addEventListener("click", () => setWallpaper({ type: "preset", value: wp.id }));
			ccWpStrip.appendChild(sw);
		}
	}

	function syncCCState() {
		blurBtn.classList.toggle("active", blurEnabled);
		rotateBtn.classList.toggle("active", rotated);
		ccPanel.querySelectorAll("[data-cc-theme]").forEach((b) => {
			b.classList.toggle("active", b.dataset.ccTheme === theme);
		});
		renderCCAccents();
		renderCCWallpapers();
		if (getFontSize) ccFontVal.textContent = `${getFontSize()}px`;
	}

	function setCCOpen(next) {
		ccOpen = !!next;
		ccPanel.classList.toggle("hidden", !ccOpen);
		ccBackdrop.classList.toggle("hidden", !ccOpen);
		ccBtn.classList.toggle("active", ccOpen);
		if (ccOpen) {
			closeMenu();
			applyWallpaper();
	syncCCState();
		}
	}

	ccBtn.addEventListener("click", (e) => {
		e.stopPropagation();
		setCCOpen(!ccOpen);
	});
	ccBackdrop.addEventListener("click", () => setCCOpen(false));
	blurBtn.addEventListener("click", () => {
		toggleBlur();
		syncCCState();
	});
	syncBtn.addEventListener("click", async () => {
		syncBtn.classList.add("active");
		try { await onSyncDisk?.(); } finally {
			setTimeout(() => syncBtn.classList.remove("active"), 400);
		}
	});
	ccPanel.addEventListener("click", (e) => {
		const tb = e.target.closest("[data-cc-theme]");
		if (tb) {
			setTheme(tb.dataset.ccTheme);
			syncCCState();
			return;
		}
		const fb = e.target.closest("[data-cc-font]");
		if (fb && getFontSize && setFontSize) {
			const next = setFontSize(getFontSize() + Number(fb.dataset.ccFont));
			ccFontVal.textContent = `${next}px`;
		}
	});
	{
		const pill = homeBar.querySelector("span");
		let startY = 0;
		let dragging = false;
		let dy = 0;
		const resetPill = () => {
			if (pill) pill.style.transform = "";
			if (activeId && windows.has(activeId)) {
				const w = windows.get(activeId);
				w.el.style.transition = "";
				w.el.style.transform = "";
				w.el.style.opacity = "";
			}
		};
		homeBar.addEventListener("pointerdown", (e) => {
			dragging = true;
			startY = e.clientY;
			dy = 0;
			homeBar.setPointerCapture?.(e.pointerId);
		});
		homeBar.addEventListener("pointermove", (e) => {
			if (!dragging) return;
			dy = Math.min(0, e.clientY - startY);
			if (pill) pill.style.transform = `translateY(${Math.max(-10, dy * 0.25)}px) scaleX(${1 - Math.min(0.14, Math.abs(dy) / 300)})`;
			if (activeId && windows.has(activeId)) {
				const w = windows.get(activeId);
				const lift = Math.max(-140, dy);
				w.el.style.transform = `translateY(${lift}px) scale(${1 - Math.min(0.1, Math.abs(lift) / 900)})`;
				w.el.style.opacity = String(Math.max(0.35, 1 - Math.abs(lift) / 220));
			}
		});
		const finishSwipe = () => {
			if (!dragging) return;
			dragging = false;
			const shouldHome = dy <= -32;
			resetPill();
			if (shouldHome) {
				setCCOpen(false);
				closeMenu();
				if (activeId && windows.has(activeId)) {
					const win = windows.get(activeId);
					win.minimized = true;
					win.el.classList.add("minimized");
					pickNextFocus();
				}
			}
		};
		homeBar.addEventListener("pointerup", finishSwipe);
		homeBar.addEventListener("pointercancel", finishSwipe);
	}
	syncCCState();

	const updateClock = () => {
		const now = new Date();
		clockEl.textContent = `${String(now.getHours()).padStart(2, "0")}:${String(now.getMinutes()).padStart(2, "0")}`;
	};
	updateClock();
	setInterval(updateClock, 15000);

	function setTheme(next) {
		theme = next;
		root.dataset.wmTheme = next;
		try { localStorage.setItem(THEME_KEY, next); } catch {}
	}

	function applyWallpaper() {
		if (wallpaper.type === "custom" && wallpaper.value) {
			const isColor = /^(#|rgb|hsl|linear-gradient|radial-gradient)/i.test(wallpaper.value.trim());
			if (isColor) {
				root.style.background = wallpaper.value.trim();
				root.style.backgroundSize = "";
			} else {
				root.style.background = `center / cover no-repeat url("${wallpaper.value.replace(/"/g, "%22")}")`;
			}
		} else {
			const found = WM_WALLPAPERS.find((w) => w.id === wallpaper.value) || WM_WALLPAPERS[0];
			root.style.background = found.css;
		}
	}

	function setWallpaper(next) {
		wallpaper = next;
		applyWallpaper();
		try { localStorage.setItem(BG_KEY, JSON.stringify(next)); } catch {}
		syncCCState();
	}

	function setAccent(hex) {
		accent = hex;
		root.style.setProperty("--wm-accent", hex);
		try { localStorage.setItem(ACCENT_KEY, hex); } catch {}
		syncCCState();
	}

	function toggleDockLabels() {
		dockLabels = !dockLabels;
		root.classList.toggle("wm-no-dock-labels", !dockLabels);
		try { localStorage.setItem(DOCK_LBL_KEY, dockLabels ? "1" : "0"); } catch {}
		return dockLabels;
	}

	function setIconSize(sz) {
		iconSize = sz;
		root.dataset.wmIconSize = sz;
		try { localStorage.setItem(ICON_SZ_KEY, sz); } catch {}
		return sz;
	}

	function resetPrefs() {
		setTheme("oled");
		setAccent("#0a84ff");
		setWallpaper({ type: "preset", value: "midnight" });
		if (!blurEnabled) toggleBlur();
		if (!dockLabels) toggleDockLabels();
		setIconSize("md");
		syncCCState();
	}

	function toggleBlur() {
		blurEnabled = !blurEnabled;
		root.classList.toggle("wm-no-blur", !blurEnabled);
		try { localStorage.setItem(BLUR_KEY, blurEnabled ? "1" : "0"); } catch {}
	}

	rotateBtn.addEventListener("click", () => {
		rotated = !rotated;
		root.classList.toggle("dwm-rotated", rotated);
		rotateBtn.classList.toggle("active", rotated);
		for (const w of windows.values()) w.onResize?.();
	});

	kbdBtn.addEventListener("click", () => { setCCOpen(false); onOpenKeyboard?.(); });
	exitBtn.addEventListener("click", () => onExit?.());

	function closeMenu() {
		menuOpen = false;
		menu.classList.add("hidden");
	}

	function renderMenu() {
		menu.innerHTML = "";
		desktopGrid.innerHTML = "";
		for (const item of apps || []) {
			const btn = document.createElement("button");
			btn.type = "button";
			btn.className = "dwm-menu-item";
			btn.innerHTML = `<span class="dwm-mi-icon">${item.icon}</span><span>${item.label}</span>`;
			btn.addEventListener("click", () => {
				closeMenu();
				item.open();
			});
			menu.appendChild(btn);

			const tile = document.createElement("button");
			tile.type = "button";
			tile.className = "dwm-de-icon";
			if (item.key) tile.dataset.app = item.key;
			tile.innerHTML = `<span class="dwm-de-tile">${item.appIcon || item.icon}</span><span class="dwm-de-label">${item.label}</span>`;
			tile.addEventListener("click", () => {
				closeMenu();
				item.open();
			});
			desktopGrid.appendChild(tile);
		}
	}
	renderMenu();

	root.addEventListener("pointerdown", (e) => {
		if (menuOpen && !e.target.closest("#dwm-menu") && !e.target.closest(".dwm-dock-add")) {
			closeMenu();
		}
	});

	function renderDock() {
		dock.innerHTML = "";
		for (const win of windows.values()) {
			const item = document.createElement("button");
			item.type = "button";
			const isActive = win.id === activeId && !win.minimized;
			item.className = "dwm-dock-item" + (isActive ? " active" : "") + (win.minimized ? " minimized" : "");
			item.title = win.title;
			item.innerHTML = `<span class="dwm-dock-icon">${win.icon || WM_ICONS.file}</span><span class="dwm-dock-label">${win.shortTitle || win.title}</span><span class="dwm-dock-dot"></span>`;
			item.addEventListener("click", () => {
				closeMenu();
				if (win.minimized) {
					win.minimized = false;
					win.el.classList.remove("minimized");
					focusWindow(win.id);
				} else if (win.id === activeId) {
					win.minimized = true;
					win.el.classList.add("minimized");
					pickNextFocus();
				} else {
					focusWindow(win.id);
				}
			});
			dock.appendChild(item);
		}
		const divider = document.createElement("span");
		divider.className = "dwm-dock-sep";
		dock.appendChild(divider);

		const addBtn = document.createElement("button");
		addBtn.type = "button";
		addBtn.className = "dwm-dock-item dwm-dock-add";
		addBtn.innerHTML = `<span class="dwm-dock-icon">${WM_ICONS.plus}</span>`;
		addBtn.title = "Open utility";
		addBtn.addEventListener("click", (e) => {
			e.stopPropagation();
			menuOpen = !menuOpen;
			menu.classList.toggle("hidden", !menuOpen);
		});
		dock.appendChild(addBtn);
	}

	function pickNextFocus() {
		let best = null;
		for (const win of windows.values()) {
			if (!win.minimized && (!best || win.z > best.z)) best = win;
		}
		activeId = best ? best.id : null;
		activeTitleEl.textContent = best ? best.title : "LiOS";
		for (const win of windows.values()) {
			win.el.classList.toggle("focused", win.id === activeId);
		}
		renderDock();
	}

	function focusWindow(id) {
		const win = windows.get(id);
		if (!win) return false;
		if (activeId === id && !win.minimized) return true;
		if (win.minimized) {
			win.minimized = false;
			win.el.classList.remove("minimized");
		}
		win.z = ++zSeq;
		win.el.style.zIndex = String(win.z);
		activeId = id;
		activeTitleEl.textContent = win.title;
		for (const other of windows.values()) {
			other.el.classList.toggle("focused", other.id === id);
		}
		renderDock();
		win.onFocus?.();
		return true;
	}

	function clampGeom(win) {
		const wsW = Math.max(240, workspace.clientWidth || window.innerWidth);
		const wsH = Math.max(180, workspace.clientHeight || window.innerHeight - 96);
		win.w = Math.max(220, Math.min(win.w, wsW));
		win.h = Math.max(160, Math.min(win.h, wsH));
		win.x = Math.max(0, Math.min(win.x, wsW - win.w));
		win.y = Math.max(0, Math.min(win.y, wsH - win.h));
		win.el.style.left = `${win.x}px`;
		win.el.style.top = `${win.y}px`;
		win.el.style.width = `${win.w}px`;
		win.el.style.height = `${win.h}px`;
	}

	function detectSnapZone(clientX, clientY) {
		const rect = workspace.getBoundingClientRect();
		const edge = 28;
		const isLandscape = rotated || rect.width > rect.height;
		if (isLandscape) {
			if (clientX - rect.left < edge) return "left";
			if (rect.right - clientX < edge) return "right";
			if (clientY - rect.top < edge) return "max";
		} else {
			if (clientY - rect.top < edge) return "top";
			if (rect.bottom - clientY < edge) return "bottom";
		}
		return null;
	}

	function showSnapPreview(zone) {
		if (!zone) {
			snapPreview.classList.remove("visible");
			return;
		}
		const wsW = workspace.clientWidth;
		const wsH = workspace.clientHeight;
		let x = 0, y = 0, w = wsW, h = wsH;
		if (zone === "top") h = Math.floor(wsH / 2) - 2;
		else if (zone === "bottom") { y = Math.floor(wsH / 2) + 2; h = wsH - y; }
		else if (zone === "left") w = Math.floor(wsW / 2) - 2;
		else if (zone === "right") { x = Math.floor(wsW / 2) + 2; w = wsW - x; }
		snapPreview.style.left = `${x}px`;
		snapPreview.style.top = `${y}px`;
		snapPreview.style.width = `${w}px`;
		snapPreview.style.height = `${h}px`;
		snapPreview.classList.add("visible");
	}

	function applySnap(win, zone) {
		if (zone === "max") {
			win.maximized = true;
			win.el.classList.add("maximized");
		} else {
			const wsW = workspace.clientWidth;
			const wsH = workspace.clientHeight;
			win.maximized = false;
			win.el.classList.remove("maximized");
			if (zone === "top") { win.x = 0; win.y = 0; win.w = wsW; win.h = Math.floor(wsH / 2) - 2; }
			else if (zone === "bottom") { win.x = 0; win.y = Math.floor(wsH / 2) + 2; win.w = wsW; win.h = wsH - win.y; }
			else if (zone === "left") { win.x = 0; win.y = 0; win.w = Math.floor(wsW / 2) - 2; win.h = wsH; }
			else if (zone === "right") { win.x = Math.floor(wsW / 2) + 2; win.y = 0; win.w = wsW - win.x; win.h = wsH; }
			clampGeom(win);
		}
		requestAnimationFrame(() => win.onResize?.());
	}

	function toggleMaximize(win) {
		win.maximized = !win.maximized;
		win.el.classList.toggle("maximized", win.maximized);
		if (!win.maximized) clampGeom(win);
		requestAnimationFrame(() => win.onResize?.());
	}

	function closeWindow(id) {
		const win = windows.get(id);
		if (!win) return;
		if (win.persistent) {
			win.minimized = true;
			win.el.classList.add("minimized");
			pickNextFocus();
			return;
		}
		win.onClose?.();
		win.el.remove();
		windows.delete(id);
		pickNextFocus();
	}

	function createWindow({
		id = `win-${winSeq++}`,
		title,
		shortTitle,
		icon = WM_ICONS.file,
		content,
		maximized = false,
		persistent = false,
		w,
		h,
		onClose,
		onFocus,
		onResize,
	}) {
		if (windows.has(id)) {
			focusWindow(id);
			return windows.get(id);
		}
		const wsW = workspace.clientWidth || window.innerWidth || 390;
		const wsH = workspace.clientHeight || (window.innerHeight - 96) || 680;
		const offset = (windows.size % 4) * 16;
		const winW = w ?? Math.min(Math.max(300, Math.round(wsW * 0.92)), wsW - 10);
		const winH = h ?? Math.min(Math.max(260, Math.round(wsH * 0.58)), wsH - 16);

		const el = document.createElement("div");
		el.className = "dwm-window" + (maximized ? " maximized" : "");
		el.innerHTML = `
			<div class="dwm-titlebar">
				<div class="dwm-lights">
					<button class="dwm-light red" type="button" aria-label="Close"><span></span></button>
					<button class="dwm-light yellow" type="button" aria-label="Minimize"><span></span></button>
					<button class="dwm-light green" type="button" aria-label="Maximize"><span></span></button>
				</div>
				<div class="dwm-win-title">${title}</div>
				<div class="dwm-title-spacer"></div>
			</div>
			<div class="dwm-body"></div>
			<div class="dwm-resize"></div>
		`;

		const body = el.querySelector(".dwm-body");
		if (content) body.appendChild(content);

		const win = {
			id,
			title,
			shortTitle: shortTitle || title,
			icon,
			el,
			body,
			x: Math.max(5, Math.round((wsW - winW) / 2) + offset),
			y: Math.max(6, Math.round((wsH - winH) / 2) + offset),
			w: winW,
			h: winH,
			z: ++zSeq,
			maximized,
			minimized: false,
			persistent,
			onClose,
			onFocus,
			onResize,
		};

		windows.set(id, win);
		workspace.appendChild(el);
		if (!maximized) clampGeom(win);

		el.addEventListener("pointerdown", (e) => { if (!e.target.closest("button, input, textarea, select, .dwm-lights")) focusWindow(id); }, { capture: true });

		const titlebar = el.querySelector(".dwm-titlebar");
		let lastTap = 0;
		titlebar.addEventListener("pointerdown", (e) => {
			if (e.target.closest(".dwm-lights")) return;
			const now = Date.now();
			if (now - lastTap < 300) {
				toggleMaximize(win);
				lastTap = 0;
				return;
			}
			lastTap = now;
			if (win.maximized) return;
			e.preventDefault();
			const startX = e.clientX;
			const startY = e.clientY;
			const origX = win.x;
			const origY = win.y;
			let snapZone = null;
			const onMove = (ev) => {
				win.x = origX + (ev.clientX - startX);
				win.y = origY + (ev.clientY - startY);
				clampGeom(win);
				snapZone = detectSnapZone(ev.clientX, ev.clientY);
				showSnapPreview(snapZone);
			};
			const onUp = () => {
				window.removeEventListener("pointermove", onMove);
				window.removeEventListener("pointerup", onUp);
				window.removeEventListener("pointercancel", onUp);
				showSnapPreview(null);
				if (snapZone) applySnap(win, snapZone);
			};
			window.addEventListener("pointermove", onMove);
			window.addEventListener("pointerup", onUp);
			window.addEventListener("pointercancel", onUp);
		});

		el.querySelector(".dwm-resize").addEventListener("pointerdown", (e) => {
			if (win.maximized) return;
			e.preventDefault();
			e.stopPropagation();
			const startX = e.clientX;
			const startY = e.clientY;
			const origW = win.w;
			const origH = win.h;
			const onMove = (ev) => {
				win.w = origW + (ev.clientX - startX);
				win.h = origH + (ev.clientY - startY);
				clampGeom(win);
				win.onResize?.();
			};
			const onUp = () => {
				window.removeEventListener("pointermove", onMove);
				window.removeEventListener("pointerup", onUp);
				window.removeEventListener("pointercancel", onUp);
			};
			window.addEventListener("pointermove", onMove);
			window.addEventListener("pointerup", onUp);
			window.addEventListener("pointercancel", onUp);
		});

		el.querySelector(".dwm-lights").addEventListener("pointerdown", (e) => { e.stopPropagation(); });
		el.querySelector(".dwm-light.red").addEventListener("click", (e) => {
			e.stopPropagation();
			closeWindow(id);
		});
		el.querySelector(".dwm-light.yellow").addEventListener("click", (e) => {
			e.stopPropagation();
			win.minimized = true;
			win.el.classList.add("minimized");
			pickNextFocus();
		});
		el.querySelector(".dwm-light.green").addEventListener("click", (e) => {
			e.stopPropagation();
			toggleMaximize(win);
		});

		focusWindow(id);
		return win;
	}

	const displayWin = createWindow({
		id: "display",
		title: "Display",
		shortTitle: "Display",
		icon: WM_ICONS.monitor,
		content: displayContent,
		maximized: true,
		persistent: true,
	});
	displayWin.minimized = true;
	displayWin.el.classList.add("minimized");
	activeId = null;
	activeTitleEl.textContent = "LiOS";
	renderDock();

	function show() {
		visible = true;
		root.classList.add("visible");
		root.setAttribute("aria-hidden", "false");
		requestAnimationFrame(() => {
			for (const w of windows.values()) {
				if (!w.maximized) clampGeom(w);
				w.onResize?.();
			}
		});
	}

	function hide() {
		visible = false;
		closeMenu();
		setCCOpen(false);
		root.classList.remove("visible");
		root.setAttribute("aria-hidden", "true");
	}

	window.addEventListener("resize", () => {
		if (!visible) return;
		for (const w of windows.values()) {
			if (!w.maximized) clampGeom(w);
			w.onResize?.();
		}
	});

	return {
		show,
		hide,
		isVisible: () => visible,
		createWindow,
		focusWindow,
		closeWindow,
		setTheme,
		getTheme: () => theme,
		toggleBlur,
		setWallpaper,
		getWallpaper: () => wallpaper,
		wallpapers: WM_WALLPAPERS,
		setAccent,
		getAccent: () => accent,
		accents: WM_ACCENTS,
		isBlurEnabled: () => blurEnabled,
		toggleDockLabels,
		getDockLabels: () => dockLabels,
		setIconSize,
		getIconSize: () => iconSize,
		resetPrefs,
	};
}
