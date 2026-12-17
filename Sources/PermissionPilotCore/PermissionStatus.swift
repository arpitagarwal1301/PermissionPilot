import Foundation

/// The authorization status of a ``Permission``.
public enum PermissionStatus: String, Hashable, Sendable, CaseIterable {
    /// The permission is granted and usable.
    case granted
    /// The permission was explicitly denied (or restricted by policy).
    case denied
    /// The permission has not been requested yet (no decision recorded).
    case notDetermined
    /// The status could not be determined (e.g. unexpected API result).
    case unknown

    /// Convenience: `true` only when ``granted``.
    public var isGranted: Bool { self == .granted }

    /// Whether the user can still act to grant this (anything but ``granted``).
    public var isActionable: Bool { self != .granted }
}

/// Why Accessibility isn't granted yet although the app is in the list — for
/// apps that need full control on macOS 27.3+ (``PermissionManager/fullControlIssue``).
public enum FullControlIssue: Sendable {
    /// Just allowed: a relaunch tells whether it's enough (and usually it is).
    case relaunchNeeded
    /// Allowed for chosen apps only ("Choose Apps").
    case chosenAppsOnly
}

/// Pure decision helpers over a status map — kept free of side effects so they
/// can be unit-tested without the live TCC database.
public enum PermissionDecision {
    /// What stands between a trusted app and full control (macOS 27.3+). macOS
    /// reports posting access only after a relaunch, so right after a grant the
    /// two choices look the same; only an app trusted without a break since it
    /// launched proves the user allowed chosen apps only.
    static func fullControlIssue(
        trusted: Bool,
        status: PermissionStatus,
        trustedSinceLaunch: Bool
    ) -> FullControlIssue? {
        guard trusted, status != .granted else { return nil }
        return trustedSinceLaunch ? .chosenAppsOnly : .relaunchNeeded
    }

    /// Accessibility status from the two trust checks. `canPostEvents` only
    /// matters when the app `needsFullControl` (see ``PermissionManager``).
    static func accessibility(
        trusted: Bool,
        canPostEvents: Bool,
        needsFullControl: Bool
    ) -> PermissionStatus {
        trusted && (canPostEvents || !needsFullControl) ? .granted : .denied
    }

    /// Whether every permission in `permissions` is ``PermissionStatus/granted``
    /// in `statuses`. An empty list is vacuously granted.
    public static func allGranted(
        _ permissions: [Permission],
        in statuses: [Permission: PermissionStatus]
    ) -> Bool {
        permissions.allSatisfy { statuses[$0] == .granted }
    }

    /// The number of `permissions` that are ``PermissionStatus/granted`` in `statuses`.
    public static func grantedCount(
        _ permissions: [Permission],
        in statuses: [Permission: PermissionStatus]
    ) -> Int {
        permissions.reduce(into: 0) { count, permission in
            if statuses[permission] == .granted { count += 1 }
        }
    }
}
