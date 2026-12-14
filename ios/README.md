# Lios — the unkernel Linux runtime as a native iOS app

A Swift + UIKit app that boots [unkernel](https://github.com/pithings/unkernel)'s
Linux kernel on an iPhone and gives it a terminal. The kernel — a real Linux
built to wasm, with an MMU, running Alpine or Debian userlands — is the project's
published artifact, unmodified. The app around it is native: a UIKit shell, a
native data disk in the app's sandbox, the device's own network stack, and a
`WKWebView` that is used for exactly what only WebKit can do here — run the wasm
with JSPI.

Requires iOS 17 or later to install; the kernel itself needs JSPI, which means
iOS 26.4+/27 WebKit on device.

## Why a web view, and what is native

The kernel's host calls suspend the guest's thread instead of blocking the page
(`wasm_switch_to`, JSPI). That is a JavaScript-engine feature: no native runtime
API can host this wasm as it is. So the runtime — `unkernel.wasm`, the SDK's
`web.mjs`, the terminal — runs in a `WKWebView`, and everything that needs the
device is native:

| Native | Replaces | File |
| --- | --- | --- |
| TCP/UDP/DNS on `Network.framework` | a page's Wisp proxy tunnel | `NetHost.swift` |
| Data disk as a sparse file via `pread`/`pwrite` | OPFS / IndexedDB | `DiskHost.swift` |
| Loopback HTTP server (`127.0.0.1`, Range, `application/wasm`) | a remote server / `file:` origin | `AssetServer.swift` |
| Settings, keys, lifecycle, errors | — | `RuntimeViewController.swift` |

The JS bridge between them is `WebApp/app/main.js`: it implements the SDK's
`NetBackend` (`native-net.js`) and `BlockDevice` (`native-disk.js`) against
messages from the native side. No SDK source is patched or rebuilt; the app
consumes `unkernel@<pinned version>` from npm.

## Layout

```
ios/
  project.yml            XcodeGen spec (the .xcodeproj is generated, not committed)
  Lios/                  the app: 10 Swift files + Info.plist
  Lios/WebApp/           built here: the page, the SDK, wasm, terminal (gitignored)
  LiosTests/             unit tests, including a real WKWebView boot
  web/                   the page's source (esbuild bundle, @wterm/dom terminal)
  scripts/               fetch-sdk.mjs (unkernel release), build-web.mjs
```

## Build

```sh
npm --prefix ios/web ci          # esbuild + @wterm/dom
node ios/scripts/fetch-sdk.mjs   # the pinned unkernel release into ios/web/sdk
node ios/scripts/build-web.mjs   # → ios/Lios/WebApp

brew install xcodegen
xcodegen generate --spec ios/project.yml

xcodebuild -project ios/Lios.xcodeproj -scheme Lios \
  -destination 'platform=iOS Simulator,name=iPhone 17' build
```

Then drag `ios/build/Build/Products/Debug-iphonesimulator/Lios.app` onto a booted
simulator, or run from Xcode. The build is unsigned: a device build needs
`CODE_SIGNING_ALLOWED=YES` and a team.

## Tests

`xcodebuild test -project ios/Lios.xcodeproj -scheme Lios -destination ...`

- `AssetServerTests` — MIME types (the wasm one decides whether the streaming
  compile works), Range forms, the path token, traversal.
- `DiskHostTests` — template with holes, block round trip, flush, reopen.
- `NetHostTests` — DNS, a refused connection, and HTTP over loopback TCP.
- `RuntimeTests` — boots the real page in a real `WKWebView`, asserts
  `WebAssembly.Suspending`/`promising` (the SDK's `checkSupport()`), boots
  `unkernel.wasm`, and runs `uname -m` in the guest, expecting `aarch64`.

`LIOS_SKIP_RUNTIME=1` skips the last one; it is the slow test.

## CI

- `.github/workflows/ios.yml` — push to `main`, pull requests, manual runs.
  Builds and tests on `macos-26` (arm64; Xcode 26.6 and the iOS 26 SDK — the
  macOS 27 image is not a GitHub Actions label yet, so the workflow takes a
  `runner` input for when it is), and uploads an unsigned simulator `.zip`
  named for the commit.
- `.github/workflows/ios-nightly.yml` — nightly at 05:00 UTC, Release
  configuration, its own artifact name and 14-day retention. Separate from the
  stable workflow on purpose: a nightly failing is not a broken commit.

Both select the newest installed iPhone simulator, so the JSPI test runs against
the newest WebKit rather than a hardcoded device name.

On the `macos-26` image the newest runtime is iOS 26.5, and unkernel needs
JSPI, which lands in Safari 27 (iOS/iPadOS 27). The WebKit boot test then
asserts that the page loads and reports no JSPI, and skips the actual boot
with that reason; it passes (one skipped) and the app shows the same message.
It runs the full boot on `macos-27` (select it with the `runner` input) or on
a Mac with Xcode 27.

## Limits (all intentional, all documented)

- **JSPI only.** Without `WebAssembly.Suspending` the page reports why and the
  app shows that instead of a broken terminal. iOS 26.4+/27 on device; the
  simulator's WebKit does provide it.
- **No IPv6** — the guest's stack carries IPv4 only (the SDK's `NetBackend`
  contract, unchanged here).
- **No half-close.** `Network.framework` cannot half-close a TCP connection:
  when the guest sends FIN the connection is closed. A server that answers only
  after reading EOF never answers.
- **No backpressure.** `pause()` is not forwarded; data keeps arriving and the
  page buffers it. Correct, less memory-friendly than Node's sockets.
- **No ICMP**, so a closed UDP port is not reported as `ECONNREFUSED`.
- **One core by default.** SMP needs `SharedArrayBuffer`, which needs cross-origin
  isolation; the SDK also offers the SMP kernel. Not enabled here yet.
- **No GPU, sound, camera, USB, Bluetooth, display** — the SDK's page platform
  offers those; this app passes none of them. The console is the UI.
- **No App Store packaging.** No icon, no signing, no privacy manifest. A
  distribution build needs those plus a review of `NSLocalNetworkUsageDescription`
  and the loopback listener.
- **Suspended when backgrounded.** iOS stops the app's timers; the kernel resumes
  when the app does.

## Verified / not verified

Everything in this repository's CI runs on GitHub's `macos-27` runners; this
directory was written on Linux, where no Xcode exists. Claims about the app
rest on that CI, not on a local build. See the workflow runs of this repository
for the actual results.
