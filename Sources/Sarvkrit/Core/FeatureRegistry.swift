import Foundation

/// The complete list of features, in display order.
///
/// Adding a feature is one file under `Features/` plus one line here. The dropdown, the
/// sidebar, the detail pane, persistence and permission gating all follow automatically.
enum FeatureRegistry {
    static func makeAll() -> [Feature] {
        [
            CutPasteFeature(),
            SnippetFeature(),
            ClipboardFeature(),
            WindowFeature(),
            QuitOnCloseFeature(),
            FileRulesFeature(),
            TrashCleanupFeature(),
            AppSweepFeature(),
            ShelfFeature(),
            ScreenshotFeature(),
            ScreenRecordingFeature(),
            PinToScreenFeature(),
            ColourPickerFeature(),
            OutputSwitcherFeature(),
            MuteMicrophoneFeature(),
            MusicBlockerFeature(),
            VolumeMixerFeature(),
            PrivacyGuardFeature(),
            DisplaysFeature(),
            NotchFeature(),
            DockFeature(),
            KeepAwakeFeature(),
            WaterReminderFeature(),
            SystemMonitorFeature(),
            FanControlFeature(),
            QuickLinksFeature(),
            OpenPathFeature(),
            AIFeature(),
            AIPromptsFeature(),
            AICustomPromptFeature(),
            AIQuickQuestionFeature(),
        ]
    }
}
