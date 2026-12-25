import Foundation

/// What the panel says first: the one thing happening now, and under it whether the Mac will sleep.
struct MenuHeadline: Equatable {
    var title: String
    var detail: String

    static func make(icon: MenuBarIconState, isRecording: Bool, isKeptAwake: Bool, sleepDisabled: Bool,
                     remaining: TimeInterval?) -> MenuHeadline {
        MenuHeadline(title: title(icon, isRecording: isRecording),
                     detail: detail(isKeptAwake: isKeptAwake, sleepDisabled: sleepDisabled, remaining: remaining))
    }

    private static func title(_ icon: MenuBarIconState, isRecording: Bool) -> String {
        if isRecording { return "Recording" }
        switch icon {
        case .cameraOn: return "The camera is on"
        case .microphoneMuted: return "Microphone muted"
        case .thirsty: return "Time for some water"
        // The line underneath says it better.
        case .awake, .systemSleepDisabled, .idle: return "All quiet"
        }
    }

    private static func detail(isKeptAwake: Bool, sleepDisabled: Bool, remaining: TimeInterval?) -> String {
        if isKeptAwake, let remaining, remaining > 0 { return "Awake for another \(duration(remaining))" }
        if sleepDisabled { return "Won't sleep, even with the lid closed" }
        return isKeptAwake ? "Awake until you turn it off" : "Your Mac sleeps as usual"
    }

    static func duration(_ interval: TimeInterval) -> String {
        let minutes = Int(interval / 60)
        if minutes < 1 { return "minute" }
        if minutes < 60 { return "\(minutes) min" }
        return minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60) min"
    }
}
