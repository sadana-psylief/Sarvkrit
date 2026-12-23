import SwiftUI

/// The words, in one place, because the notice and Settings must not tell different stories.
enum UsageCountText {
    static let contents = """
        Sarvkrit's version, your macOS version, Apple silicon or Intel, and whether it's your \
        first count this month. No name, no ID, and nothing about what you do or which apps you use.
        """

    static let settingsFooter = """
        Once a day, Sarvkrit's update check also tells its maker that it's in use somewhere. It \
        sends \(contents) sarvkrit.com sees your internet address, as any website does, and \
        doesn't pass it on with the count. It is only ever sent with an update check.
        """
}

/// Shown in the menu until it is answered. Counting waits for it: see `UsagePing.isAllowed`.
///
/// Only this starts the wait. Settings doesn't, because its switch can be scrolled out of sight. So
/// someone who has hidden the menu bar icon isn't counted unless they use that switch.
struct UsageCountNotice: View {
    @ObservedObject var usage: UsageCount

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.sm) {
            Text(usage.isOn ? "Sarvkrit counts how many Macs use it" : "Help count how many Macs use Sarvkrit?")
                .font(.subheadline.weight(.semibold))
            Text("Once a day, its update check sends \(UsageCountText.contents) Settings has the details and a switch.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Theme.Space.sm) {
                Button(usage.isOn ? "OK" : "Count This Mac") { usage.isOn = true }
                Button(usage.isOn ? "Turn Off" : "No Thanks") { usage.isOn = false }
            }
            .controlSize(.small)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Theme.Space.sm)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        )
        .onAppear { usage.noticeWasShown() }
    }
}

struct UsageCountSection: View {
    @ObservedObject var usage: UsageCount

    var body: some View {
        if usage.isAvailable {
            Section {
                Toggle("Count This Mac Anonymously", isOn: $usage.isOn)
            } footer: {
                Text(UsageCountText.settingsFooter)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
