import Foundation
import UserNotifications
import os

/// Shows the message from a rule's Notify action as a system notification.
///
/// A real notification rather than the HUD in `ToastPresenter`: rules run in the background, often
/// while nobody is looking, and a notification is still in Notification Center afterwards.
///
/// Permission is asked for the first time a rule has something to say, not at launch. Most people
/// never write a Notify rule, and they should never see the prompt.
final class RuleNotifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = RuleNotifier()

    private let log = Logger(subsystem: AppIdentity.logSubsystem, category: "FileRules")

    func post(_ message: String) {
        // Global side effects stay out of the test suite — see `AppIdentity.isRunningTests`.
        guard !AppIdentity.isRunningTests else { return }

        let center = UNUserNotificationCenter.current()
        // Without a delegate macOS drops the banner while one of our own windows is in front. Never
        // replaces one that is already there.
        if center.delegate == nil { center.delegate = self }

        // Asks once. After that it only reports the answer already given.
        center.requestAuthorization(options: [.alert]) { [log] granted, error in
            guard granted else {
                log.error("""
                    rule notification not shown, notifications are off for Sarvkrit: \
                    \(error?.localizedDescription ?? "not allowed", privacy: .public)
                    """)
                return
            }
            let content = UNMutableNotificationContent()
            content.title = "File Rules"
            content.body = message
            // A new identifier each time, so a rule that files ten things doesn't show only the last.
            let request = UNNotificationRequest(
                identifier: "file-rules.\(UUID().uuidString)", content: content, trigger: nil)
            center.add(request) { error in
                if let error {
                    log.error("couldn't show a rule notification: \(error.localizedDescription, privacy: .public)")
                } else {
                    log.info("rule notification shown: \(message, privacy: .public)")
                }
            }
        }
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list])
    }
}
