import AudioToolbox
import AVFoundation
import Foundation

final class DockVoiceMemo {
    private let directory: URL
    private var recorder: AVAudioRecorder?
    private var started: Date?
    private var ticker: Timer?
    private let onChange: (Bool, TimeInterval) -> Void

    init(directory: URL, onChange: @escaping (Bool, TimeInterval) -> Void) {
        self.directory = directory
        self.onChange = onChange
    }

    func toggle() {
        if recorder == nil { start() } else { stop() }
    }

    func stop() {
        recorder?.stop()
        recorder = nil
        ticker?.invalidate()
        ticker = nil
        started = nil
        onChange(false, 0)
    }

    func recordings() -> [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: [.creationDateKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        return urls.filter { $0.pathExtension == "m4a" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }

    private func start() {
        AVCaptureDevice.requestAccess(for: .audio) { [weak self] allowed in
            DispatchQueue.main.async {
                guard allowed, let self else { return }
                self.begin()
            }
        }
    }

    private func begin() {
        let url = directory.appendingPathComponent(UUID().uuidString + ".m4a")
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 44_100,
            AVNumberOfChannelsKey: 1,
        ]
        recorder = try? AVAudioRecorder(url: url, settings: settings)
        recorder?.record()
        started = Date()
        onChange(true, 0)
        ticker = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self, let started = self.started else { return }
            self.onChange(true, Date().timeIntervalSince(started))
        }
    }
}
