// SPDX-License-Identifier: MIT
// Crisp UI glyph icons (Lucide) + rich macOS/iOS-style multi-layer app icons (100% offline SVG).

const svg = (body) =>
	`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${body}</svg>`;

export const WM_ICONS = {
	terminal: svg(`<path d="M12 19h8"/><path d="m4 17 6-6-6-6"/>`),
	folder: svg(`<path d="M20 20a2 2 0 0 0 2-2V8a2 2 0 0 0-2-2h-7.9a2 2 0 0 1-1.69-.9L9.6 3.9A2 2 0 0 0 7.93 3H4a2 2 0 0 0-2 2v13a2 2 0 0 0 2 2Z"/>`),
	globe: svg(`<circle cx="12" cy="12" r="10"/><path d="M12 2a14.5 14.5 0 0 0 0 20 14.5 14.5 0 0 0 0-20"/><path d="M2 12h20"/>`),
	monitor: svg(`<rect width="20" height="14" x="2" y="3" rx="2"/><line x1="8" x2="16" y1="21" y2="21"/><line x1="12" x2="12" y1="17" y2="21"/>`),
	activity: svg(`<path d="M22 12h-2.48a2 2 0 0 0-1.93 1.46l-2.35 8.36a.25.25 0 0 1-.48 0L9.24 2.18a.25.25 0 0 0-.48 0l-2.35 8.36A2 2 0 0 1 4.49 12H2"/>`),
	calculator: svg(`<rect width="16" height="20" x="4" y="2" rx="2"/><line x1="8" x2="16" y1="6" y2="6"/><line x1="16" x2="16" y1="14" y2="18"/><path d="M16 10h.01"/><path d="M12 10h.01"/><path d="M8 10h.01"/><path d="M12 14h.01"/><path d="M8 14h.01"/><path d="M12 18h.01"/><path d="M8 18h.01"/>`),
	clock: svg(`<circle cx="12" cy="12" r="10"/><path d="M12 6v6l4 2"/>`),
	settings: svg(`<path d="M9.671 4.136a2.34 2.34 0 0 1 4.659 0 2.34 2.34 0 0 0 3.319 1.915 2.34 2.34 0 0 1 2.33 4.033 2.34 2.34 0 0 0 0 3.831 2.34 2.34 0 0 1-2.33 4.033 2.34 2.34 0 0 0-3.319 1.915 2.34 2.34 0 0 1-4.659 0 2.34 2.34 0 0 0-3.32-1.915 2.34 2.34 0 0 1-2.33-4.033 2.34 2.34 0 0 0 0-3.831A2.34 2.34 0 0 1 6.35 6.051a2.34 2.34 0 0 0 3.319-1.915"/><circle cx="12" cy="12" r="3"/>`),
	file: svg(`<path d="M15 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V7Z"/><path d="M14 2v4a2 2 0 0 0 2 2h4"/>`),
	plus: svg(`<path d="M5 12h14"/><path d="M12 5v14"/>`),
	sliders: svg(`<line x1="21" x2="14" y1="4" y2="4"/><line x1="10" x2="3" y1="4" y2="4"/><line x1="21" x2="12" y1="12" y2="12"/><line x1="8" x2="3" y1="12" y2="12"/><line x1="21" x2="16" y1="20" y2="20"/><line x1="12" x2="3" y1="20" y2="20"/><line x1="14" x2="14" y1="2" y2="6"/><line x1="8" x2="8" y1="10" y2="14"/><line x1="16" x2="16" y1="18" y2="22"/>`),
	rotate: svg(`<path d="M21 12a9 9 0 1 1-9-9c2.52 0 4.93 1 6.74 2.74L21 8"/><path d="M21 3v5h-5"/>`),
	keyboard: svg(`<rect width="20" height="16" x="2" y="4" rx="2"/><path d="M6 8h.01"/><path d="M10 8h.01"/><path d="M14 8h.01"/><path d="M18 8h.01"/><path d="M8 12h.01"/><path d="M12 12h.01"/><path d="M16 12h.01"/><path d="M7 16h10"/>`),
	refresh: svg(`<path d="M3 12a9 9 0 0 1 9-9 9.75 9.75 0 0 1 6.74 2.74L21 8"/><path d="M21 3v5h-5"/><path d="M21 12a9 9 0 0 1-9 9 9.75 9.75 0 0 1-6.74-2.74L3 16"/><path d="M8 16H3v5"/>`),
	blur: svg(`<circle cx="12" cy="12" r="9"/><path d="M12 3a9 9 0 0 0 0 18"/>`),
	chevronLeft: svg(`<path d="m15 18-6-6 6-6"/>`),
};

const appSvg = (body) =>
	`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" aria-hidden="true">${body}</svg>`;

// Rich macOS / iOS-style multi-layered app icons
export const WM_APP_ICONS = {
	terminal: appSvg(`
		<defs>
			<linearGradient id="tbg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#3a3d45"/><stop offset="1" stop-color="#17191e"/></linearGradient>
			<linearGradient id="tscr" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#1b1d23"/><stop offset="1" stop-color="#0b0c10"/></linearGradient>
		</defs>
		<rect width="64" height="64" rx="15" fill="url(#tbg)"/>
		<rect x="3" y="3" width="58" height="58" rx="12" fill="url(#tscr)" stroke="rgba(255,255,255,0.08)" stroke-width="1"/>
		<path d="M16 21l10 9-10 9" fill="none" stroke="#ffffff" stroke-width="4.2" stroke-linecap="round" stroke-linejoin="round"/>
		<rect x="30" y="36" width="16" height="4.2" rx="2.1" fill="#32d74b"/>
	`),
	files: appSvg(`
		<defs>
			<linearGradient id="fbg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#ffffff"/><stop offset="1" stop-color="#e8edf5"/></linearGradient>
			<linearGradient id="fback" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#1b85f3"/><stop offset="1" stop-color="#0a66d0"/></linearGradient>
			<linearGradient id="ffront" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#60c2ff"/><stop offset="1" stop-color="#1890ff"/></linearGradient>
		</defs>
		<rect width="64" height="64" rx="15" fill="url(#fbg)"/>
		<path d="M11 20a4 4 0 0 1 4-4h10.5c1.5 0 2.9.8 3.6 2.1l1.2 1.9H49a4 4 0 0 1 4 4v18H11z" fill="url(#fback)"/>
		<rect x="14" y="21.5" width="36" height="6" rx="2" fill="#d8ebff" opacity="0.9"/>
		<rect x="11" y="24" width="42" height="24" rx="4.5" fill="url(#ffront)"/>
		<rect x="11" y="24" width="42" height="2" rx="1" fill="rgba(255,255,255,0.45)"/>
	`),
	web: appSvg(`
		<defs>
			<linearGradient id="wbg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#ffffff"/><stop offset="1" stop-color="#eef2f7"/></linearGradient>
			<radialGradient id="wdial" cx="35%" cy="25%" r="80%"><stop offset="0" stop-color="#4fd1ff"/><stop offset="0.5" stop-color="#0a84ff"/><stop offset="1" stop-color="#004bb5"/></radialGradient>
		</defs>
		<rect width="64" height="64" rx="15" fill="url(#wbg)"/>
		<circle cx="32" cy="32" r="22" fill="url(#wdial)"/>
		<circle cx="32" cy="32" r="19" fill="none" stroke="rgba(255,255,255,0.4)" stroke-width="1" stroke-dasharray="2 3"/>
		<polygon points="32,32 43,21 35,35" fill="#ff453a"/>
		<polygon points="32,32 21,43 29,29" fill="#ffffff"/>
		<circle cx="32" cy="32" r="2.2" fill="#e5e7eb"/>
	`),
	display: appSvg(`
		<defs>
			<linearGradient id="dbg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#1e2230"/><stop offset="1" stop-color="#0e1017"/></linearGradient>
			<linearGradient id="dscr" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#5e5ce6"/><stop offset="0.5" stop-color="#0a84ff"/><stop offset="1" stop-color="#30d158"/></linearGradient>
			<linearGradient id="dstand" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#d4d4d8"/><stop offset="1" stop-color="#71717a"/></linearGradient>
		</defs>
		<rect width="64" height="64" rx="15" fill="url(#dbg)"/>
		<rect x="26" y="44" width="12" height="7" rx="1" fill="url(#dstand)"/>
		<rect x="20" y="49.5" width="24" height="2.8" rx="1.4" fill="#a1a1aa"/>
		<rect x="9" y="13" width="46" height="32" rx="4.5" fill="#27272a" stroke="#52525b" stroke-width="1.2"/>
		<rect x="12" y="16" width="40" height="26" rx="2.5" fill="url(#dscr)"/>
		<circle cx="42" cy="24" r="9" fill="#ff375f" opacity="0.45"/>
	`),
	monitor: appSvg(`
		<defs>
			<linearGradient id="mbg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#1c2321"/><stop offset="1" stop-color="#0a0e0d"/></linearGradient>
			<linearGradient id="mline" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="#30d158"/><stop offset="1" stop-color="#34e5a0"/></linearGradient>
		</defs>
		<rect width="64" height="64" rx="15" fill="url(#mbg)"/>
		<g stroke="rgba(48,209,88,0.16)" stroke-width="1">
			<line x1="8" y1="20" x2="56" y2="20"/><line x1="8" y1="32" x2="56" y2="32"/><line x1="8" y1="44" x2="56" y2="44"/>
			<line x1="20" y1="8" x2="20" y2="56"/><line x1="32" y1="8" x2="32" y2="56"/><line x1="44" y1="8" x2="44" y2="56"/>
		</g>
		<path d="M8 35h11l5-15 8 27 6-18 4 6h14" fill="none" stroke="url(#mline)" stroke-width="3.6" stroke-linecap="round" stroke-linejoin="round"/>
	`),
	calc: appSvg(`
		<defs>
			<linearGradient id="cbg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#2c2c30"/><stop offset="1" stop-color="#141416"/></linearGradient>
		</defs>
		<rect width="64" height="64" rx="15" fill="url(#cbg)"/>
		<rect x="11" y="10" width="42" height="12" rx="4" fill="#3a3a3f"/>
		<circle cx="17" cy="30" r="5" fill="#636366"/>
		<circle cx="32" cy="30" r="5" fill="#636366"/>
		<circle cx="47" cy="30" r="5" fill="#ff9f0a"/>
		<circle cx="17" cy="42" r="5" fill="#636366"/>
		<circle cx="32" cy="42" r="5" fill="#636366"/>
		<rect x="42" y="37" width="10" height="18" rx="5" fill="#ff9f0a"/>
		<rect x="12" y="49" width="25" height="6" rx="3" fill="#8e8e93"/>
	`),
	clock: appSvg(`
		<defs>
			<linearGradient id="clbg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#232327"/><stop offset="1" stop-color="#0d0d10"/></linearGradient>
		</defs>
		<rect width="64" height="64" rx="15" fill="url(#clbg)"/>
		<circle cx="32" cy="32" r="21.5" fill="#ffffff"/>
		<g stroke="#1c1c1e" stroke-width="2.1" stroke-linecap="round">
			<line x1="32" y1="13.5" x2="32" y2="16.5"/><line x1="32" y1="47.5" x2="32" y2="50.5"/>
			<line x1="13.5" y1="32" x2="16.5" y2="32"/><line x1="47.5" y1="32" x2="50.5" y2="32"/>
		</g>
		<line x1="32" y1="32" x2="23" y2="25" stroke="#1c1c1e" stroke-width="3.2" stroke-linecap="round"/>
		<line x1="32" y1="32" x2="43" y2="22" stroke="#1c1c1e" stroke-width="2.4" stroke-linecap="round"/>
		<line x1="32" y1="35" x2="32" y2="16" stroke="#ff9f0a" stroke-width="1.5" stroke-linecap="round"/>
		<circle cx="32" cy="32" r="2.2" fill="#ff9f0a"/>
	`),
	settings: appSvg(`
		<defs>
			<linearGradient id="sbg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#9ca3af"/><stop offset="1" stop-color="#4b5563"/></linearGradient>
			<linearGradient id="sgear" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#f4f4f5"/><stop offset="1" stop-color="#a1a1aa"/></linearGradient>
		</defs>
		<rect width="64" height="64" rx="15" fill="url(#sbg)"/>
		<circle cx="32" cy="32" r="22" fill="#27272a"/>
		<g transform="translate(32 32)">
			<g fill="url(#sgear)">
				<rect x="-4" y="-21" width="8" height="42" rx="2.5"/>
				<rect x="-4" y="-21" width="8" height="42" rx="2.5" transform="rotate(45)"/>
				<rect x="-4" y="-21" width="8" height="42" rx="2.5" transform="rotate(90)"/>
				<rect x="-4" y="-21" width="8" height="42" rx="2.5" transform="rotate(135)"/>
			</g>
			<circle r="15" fill="url(#sgear)"/>
			<circle r="8.5" fill="#27272a"/>
			<circle r="5.5" fill="#52525b"/>
		</g>
	`),
};
