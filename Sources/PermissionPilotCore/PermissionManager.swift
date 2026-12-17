import Foundation
import AppKit
import Combine

/// The live permission engine: an `@MainActor` `ObservableObject` that publishes
/// the current status of every declared permission and drives detection,
/// requests, deep-links, and relaunch.
///
/// Declare what your app needs, then observe `statuses` / `allRequiredGranted`
/// from SwiftUI:
///
/// ```swift
/// @StateObject var permissions = PermissionManager(
///     required: [.accessibility, .screenRecording],
///     optional: [.camera]
/// )
/// ```
///
/// The manager re-checks automatically when the app becomes active (the user
/// returning from System Settings) and via a light fallback poll, so rows flip
/// to ✓ without any manual refresh.
@MainActor
public final class PermissionManager: ObservableObject {

    /// Permissions the app cannot function without. Onboarding cannot be
    /// completed until all of these are granted.
    public let required: [Permission]

    /// Permissions that enhance the app but are skippable.
    public let optional: [Permission]

    /// Required + optional, in declaration order, de-duplicated.
    public let allPermissions: [Permission]

    /// Live status for every declared permission. Published for SwiftUI.
    @Published public private(set) var statuses: [Permission: PermissionStatus] = [:]

    /// The permission whose first-time **macOS prompt** ("Open System Settings /
    /// Deny") is on screen right now, if any. While it's up the pane is left to
    /// that prompt's button — UI should point the user at it.
    @Published public private(set) var systemPromptShowing: Permission?

    /// Whether the app needs Accessibility for the whole Mac, e.g. for an event
    /// tap. See `init`.
    public let needsFullControl: Bool

    /// What the app does with full control, shown before and next to macOS' red
    /// warning. See `init`.
    public let fullControlExplanation: FullControlExplanation?

    /// macOS 27.3+: the app is in the list but doesn't have the full control it
    /// needs yet, and why. ``status(for:)`` reports Accessibility as not granted
    /// meanwhile. `nil` when there's nothing to fix.
    @Published public private(set) var fullControlIssue: FullControlIssue?
    private var trustedSinceLaunch: Bool?
    /// Permissions requested in this run; see ``relaunchSuggested``.
    @Published private var requested: Set<Permission> = []

    private let infoOverrides: [Permission: PermissionInfo]
    private let pollInterval: TimeInterval
    /// When `true`, statuses are fixed (preview/snapshot/test) and `refresh()`
    /// and `request(_:)` are no-ops so live detection can't clobber them.
    private let isStatic: Bool
    private var activationObserver: NSObjectProtocol?
    private var pollTimer: Timer?

    /// Creates a manager for the given permissions.
    ///
    /// - Parameters:
    ///   - required: Permissions that must be granted to finish onboarding.
    ///   - optional: Skippable permissions, shown after the required ones.
    ///   - infoOverrides: Per-permission title/reason/icon overrides.
    ///   - needsFullControl: Pass `true` if the app needs Accessibility for the
    ///     whole Mac (event taps, posting events to any app). On macOS 27.3+
    ///     Accessibility then counts as granted only with **Override System
    ///     Protections**, not with **Choose Apps**. No effect before 27.3.
    ///   - fullControlExplanation: What your app really does with full control.
    ///     macOS 27.3+ shows a long red warning about what it *could* do; the
    ///     helper puts your answers next to it. `nil` leaves them out.
    ///   - pollInterval: Fallback re-check interval in seconds (default 2).
    public init(
        required: [Permission],
        optional: [Permission] = [],
        infoOverrides: [Permission: PermissionInfo] = [:],
        needsFullControl: Bool = false,
        fullControlExplanation: FullControlExplanation? = nil,
        pollInterval: TimeInterval = 2.0
    ) {
        self.required = required
        let dedupedOptional = optional.filter { !required.contains($0) }
        self.optional = dedupedOptional
        self.allPermissions = required + dedupedOptional
        self.infoOverrides = infoOverrides
        self.needsFullControl = needsFullControl
        self.fullControlExplanation = fullControlExplanation
        self.pollInterval = pollInterval
        self.isStatic = false
        refresh()
        startMonitoring()
    }

    /// Creates a manager with **fixed** statuses and no live monitoring — for
    /// SwiftUI previews, snapshots, and tests. The status map never changes.
    public init(
        required: [Permission],
        optional: [Permission] = [],
        statuses: [Permission: PermissionStatus],
        infoOverrides: [Permission: PermissionInfo] = [:],
        needsFullControl: Bool = false,
        fullControlExplanation: FullControlExplanation? = nil,
        fullControlIssue: FullControlIssue? = nil
    ) {
        self.required = required
        let dedupedOptional = optional.filter { !required.contains($0) }
        self.optional = dedupedOptional
        self.allPermissions = required + dedupedOptional
        self.infoOverrides = infoOverrides
        self.needsFullControl = needsFullControl
        self.fullControlExplanation = fullControlExplanation
        self.fullControlIssue = fullControlIssue
        self.pollInterval = 0
        self.isStatic = true
        self.statuses = statuses
        // Intentionally no refresh()/startMonitoring(): fixed preview state.
    }

    deinit {
        if let observer = activationObserver {
            NotificationCenter.default.removeObserver(observer) // safe off-thread
        }
        // `Timer.invalidate()` only takes effect on the run loop the timer was
        // scheduled on (main). A `@MainActor` deinit can run off-main, so capture
        // a local and hop to main — unconditionally safe from deinit.
        if let timer = pollTimer {
            DispatchQueue.main.async { timer.invalidate() }
        }
    }

    // MARK: Querying

    /// The current status for `permission` (``PermissionStatus/unknown`` if not tracked).
    public func status(for permission: Permission) -> PermissionStatus {
        statuses[permission] ?? .unknown
    }

    /// The (possibly overridden) display info for `permission`.
    public func info(for permission: Permission) -> PermissionInfo {
        infoOverrides[permission] ?? permission.defaultInfo
    }

    /// Whether every `required` permission is granted.
    public var allRequiredGranted: Bool {
        PermissionDecision.allGranted(required, in: statuses)
    }

    /// Whether every `optional` permission is granted.
    public var allOptionalGranted: Bool {
        PermissionDecision.allGranted(optional, in: statuses)
    }

    /// Count of granted permissions among `permissions` (default: all).
    public func grantedCount(of permissions: [Permission]? = nil) -> Int {
        PermissionDecision.grantedCount(permissions ?? allPermissions, in: statuses)
    }

    /// Whether any granted permission may need a relaunch to take effect.
    public var needsRelaunch: Bool {
        allPermissions.contains { $0.mayRequireRelaunch && status(for: $0) == .granted }
    }

    /// Whether a relaunch may be all that's missing: the user was sent to allow a
    /// permission whose grant only applies after quit & reopen (Input Monitoring;
    /// pre-Sequoia Screen Recording), and it still reads as not granted. The UI
    /// should surface a "Quit & Reopen" affordance then, not before.
    public var relaunchSuggested: Bool {
        fullControlIssue == .relaunchNeeded || allPermissions.contains(where: relaunchPending)
    }

    /// Titles of permissions that may need a relaunch to take effect (ungranted).
    public var relaunchPendingTitles: [String] {
        allPermissions
            .filter(relaunchPending)
            .map { info(for: $0).title }
    }

    private func relaunchPending(_ permission: Permission) -> Bool {
        permission.mayRequireRelaunch && status(for: permission) != .granted
            && (isStatic || requested.contains(permission))
    }

    /// Whether `permission` arrives with Accessibility, so the user should allow
    /// that first: on macOS 27.3+, **Override System Protections** also turns on
    /// Input Monitoring, unless it was asked for and left off before (measured on
    /// 26C62, twice). `false` once Accessibility is granted, so a permission that
    /// didn't come along can still be allowed by itself.
    public func comesWithAccessibility(_ permission: Permission) -> Bool {
        permission == .inputMonitoring && status(for: permission) != .granted
            && needsFullControl && Permission.accessibility.usesOverrideList
            && allPermissions.contains(.accessibility) && status(for: .accessibility) != .granted
    }

    // MARK: Actions

    /// Re-detects the status of every declared permission. Cheap; safe to call often.
    /// No-op for a fixed (preview/snapshot/test) manager.
    public func refresh() {
        guard !isStatic else { return }
        var updated = statuses
        for permission in allPermissions {
            updated[permission] = detect(permission)
        }
        if needsFullControl, let accessibility = updated[.accessibility] {
            let trusted = PermissionProbe.accessibilityStatus() == .granted
            let sinceLaunch = trusted && (trustedSinceLaunch ?? true)
            trustedSinceLaunch = sinceLaunch
            let issue = PermissionDecision.fullControlIssue(
                trusted: trusted, status: accessibility, trustedSinceLaunch: sinceLaunch)
            if issue != fullControlIssue {
                // Limited access was removed, to be added again with full
                // control: put the app back under + → Recently Requested.
                if issue == nil, accessibility != .granted { PermissionProbe.listAsRecentlyRequested() }
                fullControlIssue = issue
            }
        }
        if updated != statuses {
            statuses = updated
        }
        // Notifications have no synchronous status API — the sync loop above reads a
        // cached value; kick an async refresh and republish only that key when it
        // returns. The poll / didBecomeActive keep it current.
        if allPermissions.contains(.notifications) {
            NotificationAuthorizer.shared.refreshStatus { [weak self] status in
                Task { @MainActor in
                    guard let self, !self.isStatic else { return }
                    if self.statuses[.notifications] != status {
                        self.statuses[.notifications] = status
                    }
                }
            }
        }
    }

    private func detect(_ permission: Permission) -> PermissionStatus {
        permission == .accessibility && needsFullControl
            ? PermissionProbe.fullControlStatus()
            : PermissionProbe.status(for: permission)
    }

    /// Requests `permission` — shows a system prompt where the OS allows, else
    /// opens the System Settings deep-link — then refreshes status.
    public func request(_ permission: Permission) {
        guard !isStatic else { return }
        requested.insert(permission)
        PermissionProbe.request(permission, promptEvents: { [weak self] showing in
            guard let self else { return }
            if showing {
                self.systemPromptShowing = permission
            } else if self.systemPromptShowing == permission {
                self.systemPromptShowing = nil
            }
        }) { [weak self] status in
            Task { @MainActor in
                guard let self else { return }
                // Accessibility comes from refresh(), which knows needsFullControl.
                if permission != .accessibility { self.statuses[permission] = status }
                self.refresh()
            }
        }
    }

    /// Opens the System Settings pane for `permission` without prompting.
    @discardableResult
    public func openSettings(for permission: Permission) -> Bool {
        SystemSettingsLink.open(permission)
    }

    /// Relaunches the app so freshly-granted permissions (Input Monitoring,
    /// pre-Sequoia Screen Recording) take effect, then terminates this instance.
    /// No-op when ``relaunchAvailable`` is false — check it first and offer
    /// manual-restart guidance instead.
    public func quitAndReopen() {
        Relauncher.relaunch()
    }

    /// Whether ``quitAndReopen()`` can actually restart this app. False for
    /// sandboxed hosts that prohibit multiple instances (the sandbox forbids
    /// the shell-helper relaunch, and `LSMultipleInstancesProhibited` closes
    /// the LaunchServices path) — there, show "quit and reopen manually" copy
    /// instead of a relaunch button.
    public var relaunchAvailable: Bool {
        Relauncher.canRelaunch
    }

    // MARK: Monitoring

    /// Begins auto re-checking on `didBecomeActive` plus a light fallback poll.
    /// Called automatically by `init`.
    public func startMonitoring() {
        guard activationObserver == nil else { return }
        activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in self.refresh() }
        }
        let timer = Timer.scheduledTimer(withTimeInterval: pollInterval, repeats: true) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in self.refresh() }
        }
        timer.tolerance = pollInterval * 0.25
        pollTimer = timer
    }

    /// Stops auto re-checking. (Monitoring also stops on deinit.)
    public func stopMonitoring() {
        if let observer = activationObserver {
            NotificationCenter.default.removeObserver(observer)
            activationObserver = nil
        }
        pollTimer?.invalidate()
        pollTimer = nil
    }
}
