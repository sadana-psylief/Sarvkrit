import AppKit
import Darwin
import Foundation

/// MediaRemote, resolved at runtime. The symbols are private and unprivileged. If a macOS release
/// removes them, now playing reads as a dash and the rest of the dock is unaffected.
enum DockNowPlayingClient {
    private static let handle: UnsafeMutableRawPointer? = {
        dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW)
    }()

    static var isAvailable: Bool {
        handle != nil && dlsym(handle, "MRMediaRemoteGetNowPlayingInfo") != nil
    }

    static func fetch(_ done: @escaping (DockTrack?) -> Void) {
        guard let handle, let symbol = dlsym(handle, "MRMediaRemoteGetNowPlayingInfo") else {
            done(nil)
            return
        }
        typealias GetInfo = @convention(c) (DispatchQueue, @convention(block) (NSDictionary?) -> Void) -> Void
        let function = unsafeBitCast(symbol, to: GetInfo.self)
        function(DispatchQueue.global(qos: .utility)) { info in
            guard let info else { done(nil); return }
            let title = info["kMRMediaRemoteNowPlayingInfoTitle"] as? String ?? ""
            let artist = info["kMRMediaRemoteNowPlayingInfoArtist"] as? String ?? ""
            guard !title.isEmpty else { done(nil); return }
            let elapsed = info["kMRMediaRemoteNowPlayingInfoElapsedTime"] as? Double ?? 0
            let duration = info["kMRMediaRemoteNowPlayingInfoDuration"] as? Double ?? 0
            let artwork = info["kMRMediaRemoteNowPlayingInfoArtworkData"] as? Data
            let rate = info["kMRMediaRemoteNowPlayingInfoPlaybackRate"] as? Double ?? 0
            done(DockTrack(
                title: title,
                artist: artist,
                elapsed: elapsed,
                duration: duration,
                artwork: artwork,
                playing: rate > 0
            ))
        }
    }

    /// User-initiated transport. Never called just because the widget appeared.
    static func send(_ command: UInt32) {
        guard let handle, let symbol = dlsym(handle, "MRMediaRemoteSendCommand") else { return }
        typealias Send = @convention(c) (UInt32, AnyObject?) -> Void
        unsafeBitCast(symbol, to: Send.self)(command, nil)
    }

    static let previous: UInt32 = 5
    static let toggle: UInt32 = 2
    static let next: UInt32 = 4
}
