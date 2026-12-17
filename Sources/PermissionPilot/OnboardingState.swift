import Foundation
import SwiftUI

/// Persists whether first-run onboarding has been completed, so hosts can show
/// the wizard once and re-open it later from settings.
///
/// Backed by `UserDefaults.standard`. SwiftUI views can bind to the same key
/// via `@AppStorage(OnboardingState.completedKey)`.
public enum OnboardingState {
    /// The `UserDefaults` / `@AppStorage` key for the completion flag.
    public static let completedKey = "permissionPilot.onboardingCompleted"

    /// Whether onboarding has been marked complete.
    public static var hasCompleted: Bool {
        UserDefaults.standard.bool(forKey: completedKey)
    }

    /// Marks onboarding complete (called automatically when the user taps Finish).
    public static func markCompleted() {
        UserDefaults.standard.set(true, forKey: completedKey)
    }

    /// Whether setup was started and not finished or closed, also when the app
    /// had to reopen for a permission to take effect. If so, present the wizard
    /// at launch even if everything is granted by now: it shows the last step.
    public internal(set) static var isUnderWay: Bool {
        get { UserDefaults.standard.bool(forKey: "permissionPilot.onboardingUnderWay") }
        set { UserDefaults.standard.set(newValue, forKey: "permissionPilot.onboardingUnderWay") }
    }

    /// Clears the completion flag so the wizard shows again.
    public static func reset() {
        UserDefaults.standard.set(false, forKey: completedKey)
    }
}
