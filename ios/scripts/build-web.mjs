// SPDX-License-Identifier: MIT
// Build the page the WKWebView loads into ios/Lios/WebApp, laid out as the
// URLs it asks for:
//
//   app/index.html      the page
//   app/main.js         this directory's src, bundled (the SDK stays external)
//   app/terminal.css    wterm's stylesheet
//   sdk/                web.mjs + unkernel.wasm (fetch-sdk.mjs)
//   vendor/wterm/wterm.wasm   the terminal core (WTerm's `wasmUrl`)
//
// `../sdk/web.mjs` is external, so it resolves from /app/main.js to
// /sdk/web.mjs and the SDK's own `new URL("./unkernel.wasm", import.meta.url)`
// keeps working: a bundler that inlined it would move both.

import { createRequire } from "node:module";
import { copyFileSync, mkdirSync, rmSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const iosDir = join(dirname(fileURLToPath(import.meta.url)), "..");
const webDir = join(iosDir, "web");
const out = join(iosDir, "Lios", "WebApp");

const require_ = createRequire(join(webDir, "package.json"));
const { build } = require_("esbuild");

rmSync(out, { recursive: true, force: true });
for (const d of ["app", "sdk", "vendor/wterm"]) mkdirSync(join(out, d), { recursive: true });

await build({
	entryPoints: [join(webDir, "src", "main.js")],
	outfile: join(out, "app", "main.js"),
	bundle: true,
	format: "esm",
	target: "safari27",
	platform: "browser",
	minify: true,
	sourcemap: false,
	external: ["../sdk/web.mjs"],
	legalComments: "none",
	logLevel: "warning",
});

copyFileSync(join(webDir, "src", "index.html"), join(out, "app", "index.html"));
copyFileSync(join(webDir, "node_modules", "@wterm", "dom", "src", "terminal.css"), join(out, "app", "terminal.css"));
copyFileSync(join(webDir, "node_modules", "@wterm", "core", "wasm", "wterm.wasm"), join(out, "vendor", "wterm", "wterm.wasm"));

// The SDK is fetched separately (fetch-sdk.mjs); a local dist may be newer.
const sdk = join(webDir, "sdk");
try {
	const { cpSync } = await import("node:fs");
	cpSync(sdk, join(out, "sdk"), { recursive: true });
} catch (e) {
	throw new Error(`build-web: no SDK in ${sdk}: run node ios/scripts/fetch-sdk.mjs first (${e.message})`);
}

const { readdirSync } = await import("node:fs");
console.log(`build-web: ${out} (sdk: ${readdirSync(join(out, "sdk")).join(", ")})`);
