// SPDX-License-Identifier: MIT
// The claim this app rests on: WebKit on iOS 27 runs the kernel.
//
// The kernel needs JSPI (JavaScript Promise Integration) for its host calls:
// wasm_switch_to and friends suspend the guest's thread instead of blocking
// the page. WebAssembly.Suspending/promising is the gate, and the SDK's
// checkSupport() reads it from the engine that will run the kernel. This test
// boots the real page in a real WKWebView, proves the gate, boots the
// published unkernel.wasm, and runs a program in the guest.
//
// It needs WebApp/ (node ios/scripts/build-web.mjs, which fetches the SDK) and
// takes a minute or two in the simulator. LIOS_SKIP_RUNTIME=1 skips it.

import UIKit
import WebKit
import XCTest

@testable import Lios

final class RuntimeTests: XCTestCase {
	// Touched only from the main actor; tearDown() is not isolated.
	private nonisolated(unsafe) var window: UIWindow?

	override func tearDown() async throws {
		let window = self.window
		self.window = nil
		await MainActor.run { window?.isHidden = true }
	}

	@MainActor
	func testWebKitBootsTheKernelAndRunsAProgram() async throws {
		try XCTSkipIf(ProcessInfo.processInfo.environment["LIOS_SKIP_RUNTIME"] == "1", "LIOS_SKIP_RUNTIME=1")

		let resources = try XCTUnwrap(Bundle.main.resourceURL)
		let webApp = resources.appendingPathComponent("WebApp", isDirectory: true)
		let kernel = webApp.appendingPathComponent("sdk/unkernel.wasm")
		try XCTSkipUnless(
			FileManager.default.fileExists(atPath: kernel.path),
			"WebApp/sdk is missing: run node ios/scripts/build-web.mjs before the tests"
		)

		let documents = FileManager.default.temporaryDirectory.appendingPathComponent("lios-runtime-\(UUID().uuidString)")
		try FileManager.default.createDirectory(at: documents, withIntermediateDirectories: true)
		defer { try? FileManager.default.removeItem(at: documents) }

		let settings = SettingsStore(documents: documents)
		settings.memoryMiB = 512
		settings.jit = true
		settings.network = false // deterministic: this test is about the CPU, not the network

		let server = AssetServer(webRoot: webApp, documents: documents)
		_ = try await server.start()
		defer { server.stop() }

		let bridge = Bridge(settings: settings)
		let configuration = WKWebViewConfiguration()
		configuration.userContentController.add(bridge, name: "nk")
		let webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 1024, height: 768), configuration: configuration)
		bridge.webView = webView

		// A web view in a window, not a detached one: WebKit throttles timers
		// in views that are not on screen, and the guest runs on timers.
		let controller = UIViewController()
		controller.view.addSubview(webView)
		let window = UIWindow(frame: webView.frame)
		window.rootViewController = controller
		window.makeKeyAndVisible()
		self.window = window

		webView.load(URLRequest(url: server.indexURL))

		let state = try await waitForBoot(webView)
		let support = (state["support"] as? [String: Any]) ?? [:]
		try XCTSkipUnless(
			support["ok"] as? Bool == true && support["jspi"] as? Bool == true,
			"this simulator has no JSPI (\(support["problems"] ?? "")); unkernel needs Safari 27+/iOS 27"
		)

		let uname = try await run(webView, "return JSON.stringify(await window.__lios.exec('/bin/sh', ['-c', 'uname -m']))")
		let parsed = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(uname.utf8)) as? [String: Any])
		let stdout = (parsed["stdout"] as? String) ?? ""
		XCTAssertTrue(stdout.contains("aarch64"), "guest uname said \(stdout) (exit \(String(describing: parsed["exitCode"])))")
	}

	/// Poll the page until it says it booted, and report why when it does not.
	@MainActor
	private func waitForBoot(_ webView: WKWebView) async throws -> [String: Any] {
		let start = Date()
		var last = [String: Any]()
		var lastCallError = ""
		var firstRaw = false
		while Date().timeIntervalSince(start) < 600 {
			let js = """
			(function () {
				try {
					if (!window.__lios) { return JSON.stringify({ booted: false, error: null, stage: document.getElementById('boot')?.textContent ?? 'page', console: '' }); }
					const s = window.__lios.state;
					return JSON.stringify({
						booted: !!s.booted,
						error: s.error,
						support: s.support,
						jspi: s.support ? s.support.jspi : null,
						stage: document.getElementById('boot')?.textContent ?? '',
						console: (s.console || '').slice(-4000),
					});
				} catch (e) { return JSON.stringify({ booted: false, error: String(e), stage: 'js-throw', console: '' }); }
			})()
			"""
			let (json, err) = await withCheckedContinuation { (cont: CheckedContinuation<(String?, String?), Never>) in
				webView.evaluateJavaScript(js) { result, error in
					if let s = result as? String { cont.resume(returning: (s, nil)) }
					else if let e = error { cont.resume(returning: (nil, String(describing: e))) }
					else { cont.resume(returning: (nil, "nil result of type \(type(of: result))")) }
				}
			}
			if let json, let data = json.data(using: .utf8), let state = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
				last = state
				if !firstRaw { NSLog("lios: first poll state = %@", json); firstRaw = true }
				if let error = state["error"] as? String, !error.isEmpty {
					// No JSPI is the expected outcome on iOS 26 simulators; the
					// caller skips the boot instead of failing.
					if !error.contains("no JSPI") {
						XCTFail("the runtime failed: \(error)\n\(state["console"] as? String ?? "")")
					}
					return state
				}
				if state["booted"] as? Bool == true { return state }
				if let support = state["support"] as? [String: Any], support["ok"] as? Bool == false {
					return state
				}
				if state["support"] == nil, Date().timeIntervalSince(start) > 180 {
					XCTFail("the page never reported support: \(lastCallError)\n\(last["console"] as? String ?? "")")
					return last
				}
			} else {
				lastCallError = err ?? "non-JSON"
				if !firstRaw { NSLog("lios: first poll failed: %@", lastCallError); firstRaw = true }
			}
			try await Task.sleep(nanoseconds: 500_000_000)
		}
		XCTFail("the kernel did not boot in 10 minutes; last state \(last); last call error \(lastCallError)")
		return last
	}

	@MainActor
	private func run(_ webView: WKWebView, _ body: String) async throws -> String {
		guard let text = try await webView.callAsyncJavaScript(body, arguments: [:], in: nil, in: .page) as? String else {
			throw XCTSkip("the page returned no text")
		}
		return text
	}
}
