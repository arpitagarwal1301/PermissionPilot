import SwiftUI
import PermissionPilotCore

/// Host customization for the onboarding wizard. The SDK ships **no branding of
/// its own** — every visible string, the icon, and the accent come from here,
/// each with a sensible default derived from `appName`.
public struct OnboardingConfiguration {
    /// The host app's name. Drives default copy and the window title.
    public var appName: String
    /// The host app's icon. `nil` shows a neutral placeholder slot.
    public var appIcon: Image?

    /// Welcome headline. Defaults to "Welcome to \(appName)".
    public var welcomeHeadline: String?
    /// Welcome subtitle. Defaults to a one-line "needs a few permissions" line.
    public var welcomeSubtitle: String?
    /// Up to three short points under the subtitle, each with an icon: quicker to
    /// read than a longer subtitle. Empty (default) shows none.
    public var welcomePoints: [Point]

    /// An SF Symbol and a few words.
    public struct Point: Hashable, Sendable {
        public var systemImage: String
        public var title: String
        public init(systemImage: String, title: String) {
            self.systemImage = systemImage
            self.title = title
        }
    }

    /// Done-screen title. Defaults to "You're all set".
    public var doneTitle: String
    /// Done-screen subtitle. Defaults to an "everything it needs" line.
    public var doneSubtitle: String?

    /// Keyboard shortcuts worth knowing, shown on the done screen.
    public var doneShortcuts: [Shortcut]
    /// The done screen's button, e.g. "Open Acme" if `onFinish` does that.
    /// Defaults to "Finish".
    public var doneButtonTitle: String?

    /// A keyboard shortcut and what it does, e.g. "⌘⇧N" and "New window".
    public struct Shortcut: Hashable, Sendable {
        public var keys: String
        public var title: String
        public init(keys: String, title: String) {
            self.keys = keys
            self.title = title
        }

        /// "⇧⌘F5" → "⇧", "⌘", "F5".
        var keyCaps: [String] {
            let modifiers = keys.prefix { "⌃⌥⇧⌘".contains($0) }
            let key = String(keys.dropFirst(modifiers.count))
            return modifiers.map(String.init) + (key.isEmpty ? [] : [key])
        }
    }

    /// Optional accent override. `nil` follows the system accent.
    public var tint: Color?

    /// Per-permission "why we need this" reason overrides.
    public var reasons: [Permission: String]

    /// When `true` (default), shows a short pre-warning that macOS may re-ask for
    /// Screen Recording periodically (the Sequoia recurring prompt).
    public var showsScreenRecordingPrewarning: Bool

    /// Whether to show the **welcome** step (default `true`). Set `false` if your
    /// app has its own intro and you only want the permissions step.
    public var showsWelcomeStep: Bool

    /// Whether to show the final **"all set"** step (default `true`). Set `false`
    /// to hand control straight back to your flow once required permissions are
    /// granted (the wizard finishes on **Continue** instead of showing a done screen).
    public var showsDoneStep: Bool

    /// Forces the wizard's appearance. `nil` (default) follows the system theme;
    /// `.light` / `.dark` pin it regardless of the system setting.
    public var colorScheme: ColorScheme?

    public init(
        appName: String,
        appIcon: Image? = nil,
        welcomeHeadline: String? = nil,
        welcomeSubtitle: String? = nil,
        welcomePoints: [Point] = [],
        doneTitle: String? = nil,
        doneSubtitle: String? = nil,
        doneShortcuts: [Shortcut] = [],
        doneButtonTitle: String? = nil,
        tint: Color? = nil,
        reasons: [Permission: String] = [:],
        showsScreenRecordingPrewarning: Bool = true,
        showsWelcomeStep: Bool = true,
        showsDoneStep: Bool = true,
        colorScheme: ColorScheme? = nil
    ) {
        self.appName = appName
        self.appIcon = appIcon
        self.welcomeHeadline = welcomeHeadline
        self.welcomeSubtitle = welcomeSubtitle
        self.welcomePoints = welcomePoints
        self.doneTitle = doneTitle ?? ppLocalized("onboarding.done.title")
        self.doneSubtitle = doneSubtitle
        self.doneShortcuts = doneShortcuts
        self.doneButtonTitle = doneButtonTitle
        self.tint = tint
        self.reasons = reasons
        self.showsScreenRecordingPrewarning = showsScreenRecordingPrewarning
        self.showsWelcomeStep = showsWelcomeStep
        self.showsDoneStep = showsDoneStep
        self.colorScheme = colorScheme
    }

    // MARK: Resolved copy

    var resolvedWelcomeHeadline: String {
        welcomeHeadline ?? ppFormat("onboarding.welcome.headline", appName)
    }

    var resolvedWelcomeSubtitle: String {
        welcomeSubtitle ?? ppFormat("onboarding.welcome.subtitle", appName)
    }

    var resolvedDoneSubtitle: String {
        doneSubtitle ?? ppFormat("onboarding.done.subtitle", appName)
    }
}
