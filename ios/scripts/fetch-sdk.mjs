// SPDX-License-Identifier: MIT
// Fetch the published unkernel SDK (the kernel's wasm and the browser entry)
// into ios/web/sdk, so the app runs the project's own compiled artifacts
// rather than a rebuild: building unkernel.wasm needs Zig, LLVM and the
// patched kernel tree, which an iOS app build must not depend on.
//
//   node ios/scripts/fetch-sdk.mjs                 # the pinned version
//   LIOS_SDK_VERSION=0.3.0-... node ios/scripts/fetch-sdk.mjs
//   LIOS_SDK_DIR=vendor/build/dist node ios/scripts/fetch-sdk.mjs   # a local dist
//
// The pinned version is the unkernel release the app is built and tested
// against; bump it with the app (ios/README.md).

import { execFileSync } from "node:child_process";
import { cpSync, existsSync, mkdirSync, mkdtempSync, readdirSync, rmSync, statSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

/** The unkernel release the app ships: web.mjs, unkernel.wasm and the renderers of the same build. */
export const SDK_VERSION = process.env.LIOS_SDK_VERSION ?? "0.3.0-261211-8c60aa6";

const here = new URL(".", import.meta.url).pathname;
const out = join(here, "..", "web", "sdk");

/** Everything web.mjs loads by relative URL, or imports on demand. */
const FILES = ["web.mjs", "unkernel.wasm", "virgl.mjs", "virgl.wasm", "kwvk-naga.wasm"];

function copyDist(from) {
	rmSync(out, { recursive: true, force: true });
	mkdirSync(out, { recursive: true });
	for (const f of FILES) {
		const src = join(from, f);
		if (!existsSync(src)) throw new Error(`fetch-sdk: ${src} is missing (is this an unkernel dist?)`);
		cpSync(src, join(out, f));
	}
	const chunks = join(from, "_chunks");
	if (existsSync(chunks)) cpSync(chunks, join(out, "_chunks"), { recursive: true });
	console.log(`fetch-sdk: ${out} (${readdirSync(out).join(", ")})`);
}

if (process.env.LIOS_SDK_DIR) {
	copyDist(process.env.LIOS_SDK_DIR);
} else {
	const tmp = mkdtempSync(join(tmpdir(), "lios-sdk-"));
	try {
		execFileSync("npm", ["pack", `unkernel@${SDK_VERSION}`, "--pack-destination", tmp, "--silent"], {
			stdio: ["ignore", "ignore", "inherit"],
		});
		const tgz = readdirSync(tmp).find((f) => f.endsWith(".tgz"));
		if (!tgz) throw new Error(`fetch-sdk: npm pack produced no tarball for unkernel@${SDK_VERSION}`);
		execFileSync("tar", ["-xzf", join(tmp, tgz), "-C", tmp]);
		const dist = join(tmp, "package", "dist");
		if (!statSync(dist).isDirectory()) throw new Error("fetch-sdk: the package has no dist/");
		copyDist(dist);
	} finally {
		rmSync(tmp, { recursive: true, force: true });
	}
}
