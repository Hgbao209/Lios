// SPDX-License-Identifier: MIT
import AVFoundation
import CoreLocation
import UIKit

final class BackgroundKeepAlive: NSObject, CLLocationManagerDelegate {
	enum Mode: String {
		case off
		case audio
		case location
	}

	private var mode: Mode = .off
	private var player: AVAudioPlayer?
	private var locationManager: CLLocationManager?
	private var bgTask: UIBackgroundTaskIdentifier = .invalid

	override init() {
		super.init()
		NotificationCenter.default.addObserver(
			self,
			selector: #selector(handleAudioInterruption(_:)),
			name: AVAudioSession.interruptionNotification,
			object: nil
		)
	}

	deinit {
		NotificationCenter.default.removeObserver(self)
		stop()
	}

	func setMode(_ raw: String) {
		let next = Mode(rawValue: raw) ?? .audio
		if next == mode {
			if next == .audio, player?.isPlaying != true { startAudio() }
			return
		}
		stop()
		mode = next
		switch next {
		case .off:
			break
		case .audio:
			startAudio()
		case .location:
			startLocation()
		}
	}

	func stop() {
		stopAudio()
		stopLocation()
		endBgTask()
		mode = .off
	}

	func appDidEnterBackground() {
		guard mode != .off else { return }
		if mode == .audio, player?.isPlaying != true {
			startAudio()
		}
		beginBgTaskSafetyNet()
	}

	func appWillEnterForeground() {
		endBgTask()
	}

	// MARK: - Silent Audio

	private func startAudio() {
		do {
			let session = AVAudioSession.sharedInstance()
			try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
			try session.setActive(true)
			if player == nil {
				let p = try AVAudioPlayer(data: Self.silentWavData())
				p.numberOfLoops = -1
				p.volume = 0.0
				p.prepareToPlay()
				player = p
			}
			player?.play()
		} catch {
			NSLog("lios: keep-alive audio failed: %@", error.localizedDescription)
		}
	}

	private func stopAudio() {
		player?.stop()
		player = nil
		try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
	}

	@objc private func handleAudioInterruption(_ note: Notification) {
		guard mode == .audio,
			  let info = note.userInfo,
			  let typeRaw = info[AVAudioSessionInterruptionTypeKey] as? UInt,
			  let type = AVAudioSession.InterruptionType(rawValue: typeRaw)
		else { return }
		if type == .ended {
			try? AVAudioSession.sharedInstance().setActive(true)
			player?.play()
		}
	}

	private static func silentWavData() -> Data {
		// 1 second of 8kHz mono 16-bit PCM silence (44-byte WAV header + 16000 zero bytes)
		let sampleRate: UInt32 = 8000
		let numChannels: UInt16 = 1
		let bitsPerSample: UInt16 = 16
		let dataSize: UInt32 = sampleRate * UInt32(numChannels) * UInt32(bitsPerSample / 8)
		let chunkSize: UInt32 = 36 + dataSize
		let byteRate: UInt32 = sampleRate * UInt32(numChannels) * UInt32(bitsPerSample / 8)
		let blockAlign: UInt16 = numChannels * (bitsPerSample / 8)

		var data = Data()
		data.append(contentsOf: "RIFF".utf8)
		data.append(contentsOf: withUnsafeBytes(of: chunkSize.littleEndian) { Array($0) })
		data.append(contentsOf: "WAVEfmt ".utf8)
		data.append(contentsOf: withUnsafeBytes(of: UInt32(16).littleEndian) { Array($0) })
		data.append(contentsOf: withUnsafeBytes(of: UInt16(1).littleEndian) { Array($0) })
		data.append(contentsOf: withUnsafeBytes(of: numChannels.littleEndian) { Array($0) })
		data.append(contentsOf: withUnsafeBytes(of: sampleRate.littleEndian) { Array($0) })
		data.append(contentsOf: withUnsafeBytes(of: byteRate.littleEndian) { Array($0) })
		data.append(contentsOf: withUnsafeBytes(of: blockAlign.littleEndian) { Array($0) })
		data.append(contentsOf: withUnsafeBytes(of: bitsPerSample.littleEndian) { Array($0) })
		data.append(contentsOf: "data".utf8)
		data.append(contentsOf: withUnsafeBytes(of: dataSize.littleEndian) { Array($0) })
		data.append(Data(count: Int(dataSize)))
		return data
	}

	// MARK: - Location

	private func startLocation() {
		let lm = locationManager ?? CLLocationManager()
		lm.delegate = self
		lm.desiredAccuracy = kCLLocationAccuracyHundredMeters
		lm.distanceFilter = kCLDistanceFilterNone
		lm.pausesLocationUpdatesAutomatically = false
		lm.allowsBackgroundLocationUpdates = true
		lm.showsBackgroundLocationIndicator = false
		locationManager = lm

		let status = lm.authorizationStatus
		if status == .notDetermined {
			lm.requestAlwaysAuthorization()
		} else if status == .authorizedAlways || status == .authorizedWhenInUse {
			lm.startUpdatingLocation()
		}
	}

	private func stopLocation() {
		locationManager?.stopUpdatingLocation()
		locationManager = nil
	}

	func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
		guard mode == .location else { return }
		if manager.authorizationStatus == .authorizedAlways || manager.authorizationStatus == .authorizedWhenInUse {
			manager.startUpdatingLocation()
		}
	}

	// MARK: - Background Task Safety Net

	private func beginBgTaskSafetyNet() {
		guard bgTask == .invalid else { return }
		bgTask = UIApplication.shared.beginBackgroundTask(withName: "LiOSKeepAlive") { [weak self] in
			self?.endBgTask()
		}
	}

	private func endBgTask() {
		if bgTask != .invalid {
			UIApplication.shared.endBackgroundTask(bgTask)
			bgTask = .invalid
		}
	}
}
