import SwiftUI

/// The windows, the panels and the menu bar icon are all AppKit's, opened from `AppDelegate`. This
/// stays a SwiftUI app for the menus it brings: without them ⌘C and ⌘V stop working in text fields.
@main
struct SarvkritApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // An app has to have a scene. This is the one kind that opens nothing at launch, and the
        // command below takes the only way to open it.
        Settings { EmptyView() }
            .commands {
                CommandGroup(replacing: .appSettings) {
                    Button("Settings…") { MainWindowController.shared.show() }
                        .keyboardShortcut(",")
                }
            }
    }
}
