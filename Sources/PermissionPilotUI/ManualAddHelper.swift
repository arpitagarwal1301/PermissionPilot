import SwiftUI
import AppKit
import Combine
import PermissionPilotCore

/// One floating "how to grant this" panel for the manual-add permissions
/// (Accessibility, Screen Recording, Input Monitoring, Full Disk Access).
///
/// A popover can't do this job: it closes the moment System Settings comes
/// forward — exactly when the user needs the draggable icon — and every
/// **Enable** click spawned a fresh one. This panel instead:
/// - is a single, reused, non-activating floating window that stays above
///   System Settings and doesn't hide when the host app deactivates;
/// - docks beside the System Settings window once it appears (unless the user
///   has moved the panel);
/// - switches content in place when another permission's **Enable** is clicked;
/// - shows a confirmation and closes itself once the permission is granted;
/// - reopens the app right after a grant that only a fresh launch can confirm
///   (``PermissionManager/fullControlIssue``), so the user needn't.
///
/// ```swift
/// ManualAddHelper.request(.accessibility, manager: manager)
/// ```
@MainActor
public final class ManualAddHelper: NSObject, NSWindowDelegate {

    private static var current: ManualAddHelper?

    private let manager: PermissionManager
    private let model: Model
    private let panel: NSPanel
    private var statusObserver: AnyCancellable?
    private var closeWork: DispatchWorkItem?
    private var reopenWork: DispatchWorkItem?
    private var dockTimer: Timer?
    private var dockAttempts = 0
    private var userMovedPanel = false
    private var stepTimer: Timer?
    private var stepTracker = OverrideStepTracker()
    private var ticksWithoutSettings = 0
    private var ticksOnStep = 0

    // MARK: Public API

    /// What an **Enable** button should do for a manual-add permission: requests
    /// it, which adds the app to the list where macOS allows and opens the pane,
    /// and shows the helper.
    ///
    /// On macOS 27.3+, an app that needs full control first gets a short notice
    /// of the red warning macOS is about to show; System Settings opens from there.
    public static func request(
        _ permission: Permission,
        manager: PermissionManager,
        appURL: URL = Bundle.main.bundleURL,
        appName: String = Bundle.main.permissionPilotAppName,
        tint: Color? = nil,
        colorScheme: ColorScheme? = nil
    ) {
        // Allow that one first; this one comes with it.
        let permission = manager.comesWithAccessibility(permission) ? .accessibility : permission
        let underWay = current.map { $0.model.permission == permission && $0.model.step != .intro } ?? false
        let needsIntro = permission.usesOverrideList && manager.needsFullControl
            && manager.fullControlIssue == nil && manager.status(for: permission) != .granted && !underWay
        if !needsIntro { manager.request(permission) }
        present(manager: manager, permission: permission, step: needsIntro ? .intro : .add,
                appURL: appURL, appName: appName, tint: tint, colorScheme: colorScheme)
    }

    /// Shows the helper for `permission`, or switches the visible helper to it.
    ///
    /// Does not request or open anything itself — pair it with
    /// ``PermissionManager/request(_:)``, or use
    /// ``request(_:manager:appURL:appName:tint:colorScheme:)`` for both.
    ///
    /// - Parameters:
    ///   - appURL: The bundle to drag (defaults to the running app).
    ///   - appName: Display name for copy (defaults to the running app's).
    ///   - tint: Accent for buttons and the drag zone (`nil` = system accent).
    ///   - colorScheme: Pins light/dark; `nil` follows the system.
    public static func show(
        manager: PermissionManager,
        permission: Permission,
        appURL: URL = Bundle.main.bundleURL,
        appName: String = Bundle.main.permissionPilotAppName,
        tint: Color? = nil,
        colorScheme: ColorScheme? = nil
    ) {
        present(manager: manager, permission: permission, step: .add,
                appURL: appURL, appName: appName, tint: tint, colorScheme: colorScheme)
    }

    private static func present(manager: PermissionManager, permission: Permission, step: OverrideStep,
                                appURL: URL, appName: String, tint: Color?, colorScheme: ColorScheme?) {
        if let helper = current, helper.manager === manager, helper.model.appURL == appURL {
            helper.model.tint = tint
            helper.switchTo(permission, step: step, colorScheme: colorScheme)
            return
        }
        current?.close()
        let helper = ManualAddHelper(manager: manager, permission: permission, step: step, appURL: appURL,
                                     appName: appName, tint: tint)
        current = helper
        helper.switchTo(permission, step: step, colorScheme: colorScheme)
    }

    /// Closes the helper if it's showing. Hosts call this when their onboarding
    /// finishes; ``OnboardingPresenter`` does it automatically.
    public static func close() {
        current?.close()
    }

    /// Whether the helper panel is currently on screen.
    public static var isShowing: Bool { current != nil }

    // For tests.
    static var currentStep: OverrideStep? { current?.model.step }
    static func startCurrent() { current?.leaveIntro() }

    /// Called when the helper appears (`true`) and goes away (`false`), so the
    /// setup window can step aside instead of covering System Settings.
    package static var onVisibilityChange: ((Bool) -> Void)?

    /// Whether a System Settings window is on screen.
    package static var isSettingsOpen: Bool { !systemSettingsWindows().isEmpty }

    // MARK: Lifecycle

    private init(manager: PermissionManager, permission: Permission, step: OverrideStep, appURL: URL,
                 appName: String, tint: Color?) {
        self.manager = manager
        self.model = Model(permission: permission, appURL: appURL, appName: appName, tint: tint)
        model.step = step   // before the panel is sized for it

        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 320),
            styleMask: [.titled, .closable, .utilityWindow, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        // No text field in here: taking the keyboard would only make the user's
        // typing beep until the panel is closed.
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = false      // NSPanel defaults to true — that's the bug we're fixing
        panel.isReleasedWhenClosed = false   // ARC owns it
        panel.titleVisibility = .hidden
        for button in [NSWindow.ButtonType.miniaturizeButton, .zoomButton] {
            panel.standardWindowButton(button)?.isHidden = true   // they do nothing here
        }
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.title = ppFormat("helper.windowTitle", appName)
        self.panel = panel
        super.init()

        model.onStart = { [weak self] in self?.leaveIntro() }
        let root = HelperView(manager: manager, model: model) { [weak self] in self?.returnToApp() }
        let hosting = NSHostingController(rootView: root)
        if #available(macOS 13.0, *) {
            hosting.sizingOptions = .preferredContentSize
        }
        panel.contentViewController = hosting
        panel.setContentSize(hosting.view.fittingSize)
        panel.delegate = self
        placeAtScreenEdge()

        statusObserver = manager.objectWillChange
            .receive(on: RunLoop.main)   // after the change
            .sink { [weak self] _ in self?.statusChanged() }
    }

    private func switchTo(_ permission: Permission, step: OverrideStep, colorScheme: ColorScheme?) {
        if let colorScheme {
            panel.appearance = NSAppearance(named: colorScheme == .dark ? .darkAqua : .aqua)
        } else {
            panel.appearance = nil
        }
        model.permission = permission
        if step == .intro || model.step == .intro { model.step = step }
        closeWork?.cancel()
        closeWork = nil
        if #unavailable(macOS 13.0) {
            panel.setContentSize(panel.contentViewController?.view.fittingSize ?? panel.frame.size)
        }
        if step == .intro {
            placeAtCenter()
        } else {
            startDocking()
            followSettings()
        }
        panel.orderFrontRegardless()
        statusChanged()
        Self.onVisibilityChange?(true)
    }

    /// The user knows what's coming: on to System Settings.
    private func leaveIntro() {
        model.step = .add
        manager.request(model.permission)
        if !userMovedPanel { placeAtScreenEdge() }
        startDocking()
        followSettings()
    }

    private func close() {
        tearDown()
        panel.delegate = nil
        panel.close()
    }

    private func tearDown() {
        closeWork?.cancel()
        reopenWork?.cancel()
        dockTimer?.invalidate()
        stepTimer?.invalidate()
        statusObserver = nil
        guard Self.current === self else { return }
        Self.current = nil
        Self.onVisibilityChange?(false)
    }

    private func returnToApp() {
        NSApp.activate(ignoringOtherApps: true)
        close()
    }

    /// Once the shown permission is granted, confirm briefly, then go away.
    private func statusChanged() {
        reopenIfNeeded()
        guard manager.status(for: model.permission) == .granted else {
            closeWork?.cancel()
            closeWork = nil
            return
        }
        guard closeWork == nil else { return }
        let work = DispatchWorkItem { [weak self] in self?.close() }
        closeWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 3, execute: work)
    }

    /// The grant is in, but only a fresh launch can tell whether it's enough.
    /// Leaves a moment to read why the app is about to disappear.
    private func reopenIfNeeded() {
        guard model.permission.usesOverrideList, manager.needsFullControl, manager.relaunchAvailable,
              manager.fullControlIssue == .relaunchNeeded
        else {
            reopenWork?.cancel()
            reopenWork = nil
            return
        }
        guard reopenWork == nil else { return }
        let work = DispatchWorkItem { [weak self] in self?.manager.quitAndReopen() }
        reopenWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    // MARK: NSWindowDelegate

    /// Sent only for user-initiated moves (title bar / background drag) — from
    /// then on we stop docking so we never yank the panel from where they put it.
    public func windowWillMove(_ notification: Notification) {
        userMovedPanel = true
        dockTimer?.invalidate()
    }

    public func windowWillClose(_ notification: Notification) {
        tearDown()
    }

    // MARK: Placement

    /// For the intro: nothing to stay clear of yet.
    private func placeAtCenter() {
        guard !userMovedPanel, let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame else { return }
        let size = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2))
    }

    /// Until System Settings shows up: the right edge of the active screen.
    private func placeAtScreenEdge() {
        guard let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame else { return }
        let size = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: visible.maxX - size.width - 24,
                                     y: visible.midY - size.height / 2))
    }

    /// System Settings opens asynchronously (over 5 s from cold, measured), or
    /// may already be open, so poll for its window and dock beside it once found.
    private func startDocking() {
        dockTimer?.invalidate()
        guard !userMovedPanel else { return }
        dockAttempts = 0
        // Target/selector timer: fires on the main run loop, so no Sendable
        // closure capturing self. The timer retains self only until it's
        // invalidated (docked, 20 s, user move, or close).
        dockTimer = Timer.scheduledTimer(timeInterval: 0.25, target: self,
                                         selector: #selector(dockTick), userInfo: nil, repeats: true)
    }

    @objc private func dockTick() {
        dockAttempts += 1
        guard !userMovedPanel, dockAttempts <= 80 else { dockTimer?.invalidate(); return }
        guard let settings = Self.mainWindow(of: Self.systemSettingsWindows()) else { return }
        let screen = NSScreen.screens.first { $0.frame.intersects(settings) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return }
        panel.setFrameOrigin(Self.dockedOrigin(panel: panel.frame.size, beside: settings, within: visible))
        dockTimer?.invalidate()
    }

    /// Where to put the panel next to System Settings (AppKit coordinates):
    /// to its right if that fits on screen, else to its left, else overlapping
    /// its right edge — top-aligned with it and clamped inside `visible`.
    nonisolated static func dockedOrigin(panel: CGSize, beside settings: CGRect,
                                         within visible: CGRect, gap: CGFloat = 12) -> CGPoint {
        var x: CGFloat
        if settings.maxX + gap + panel.width <= visible.maxX {
            x = settings.maxX + gap
        } else if settings.minX - gap - panel.width >= visible.minX {
            x = settings.minX - gap - panel.width
        } else {
            x = visible.maxX - panel.width - gap
        }
        x = min(max(x, visible.minX), visible.maxX - panel.width)
        var y = settings.maxY - panel.height
        y = min(max(y, visible.minY), visible.maxY - panel.height)
        return CGPoint(x: x, y: y)
    }

    // MARK: Following System Settings

    /// Keeps the guide at the step System Settings is at.
    private func followSettings() {
        stepTimer?.invalidate()
        stepTracker = OverrideStepTracker()
        ticksWithoutSettings = 0
        ticksOnStep = 0
        guard model.permission.usesOverrideList else { return }
        stepTimer = Timer.scheduledTimer(timeInterval: 0.3, target: self,
                                         selector: #selector(stepTick), userInfo: nil, repeats: true)
    }

    @objc private func stepTick() {
        let windows = Self.systemSettingsWindows()
        // It can take over 5 s to open; after that, offer a way back to it.
        ticksWithoutSettings = windows.isEmpty ? ticksWithoutSettings + 1 : 0
        let missing = ticksWithoutSettings > 25
        if model.settingsMissing != missing { model.settingsMissing = missing }

        guard let main = Self.mainWindow(of: windows) else { return }
        let sheets = windows.filter { $0 != main }.map(\.size)
        var seen = OverrideStep.showing(sheets: sheets)
        // Fine for an app that doesn't need the whole Mac.
        if seen == .wrongList, !manager.needsFullControl { seen = nil }
        let step = model.step
        if let next = stepTracker.update(seen) { model.step = next }
        // Back and Next only clutter the guide while it moves along by itself.
        ticksOnStep = step == model.step ? ticksOnStep + 1 : 0
        let stuck = ticksOnStep > 50
        if model.offersNavigation != stuck { model.offersNavigation = stuck }
    }

    /// Sheets are windows of their own, and narrower.
    nonisolated static func mainWindow(of windows: [CGRect]) -> CGRect? {
        windows.max { $0.width < $1.width }
    }

    /// System Settings' on-screen windows, in AppKit coordinates.
    /// Window bounds and owners need no permission (only titles are gated).
    private static func systemSettingsWindows() -> [CGRect] {
        let pids = Set(NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.systempreferences")
            .map(\.processIdentifier))
        guard !pids.isEmpty,
              let primary = NSScreen.screens.first,
              let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]]
        else { return [] }
        return info.compactMap { window in
            guard let pid = window[kCGWindowOwnerPID as String] as? pid_t, pids.contains(pid),
                  (window[kCGWindowLayer as String] as? Int) == 0,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: bounds),
                  rect.width > 200, rect.height > 200
            else { return nil }
            // Quartz window bounds are top-left–origin; flip to AppKit's.
            return CGRect(x: rect.minX, y: primary.frame.maxY - rect.maxY,
                          width: rect.width, height: rect.height)
        }
    }
}

// MARK: - Content

extension ManualAddHelper {

    @MainActor
    final class Model: ObservableObject {
        @Published var permission: Permission
        @Published var tint: Color?
        /// Where the user is in ``OverrideGuide``.
        @Published var step = OverrideStep.add
        @Published var settingsMissing = false
        @Published var offersNavigation = false
        var onStart: () -> Void = {}
        let appURL: URL
        let appName: String

        init(permission: Permission, appURL: URL, appName: String, tint: Color?) {
            self.permission = permission
            self.appURL = appURL
            self.appName = appName
            self.tint = tint
        }
    }

    struct HelperView: View {
        @ObservedObject var manager: PermissionManager
        @ObservedObject var model: Model
        let onReturn: () -> Void

        private var isGranted: Bool { manager.status(for: model.permission) == .granted }

        var body: some View {
            Group {
                if isGranted {
                    grantedView
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        if model.permission.usesOverrideList {
                            OverrideGuide(manager: manager, appURL: model.appURL, appName: model.appName,
                                          step: $model.step, settingsMissing: model.settingsMissing,
                                          offersNavigation: model.offersNavigation,
                                          onStart: model.onStart)
                        } else {
                            DragToAuthorizeView(manager: manager, permission: model.permission,
                                                appURL: model.appURL, appName: model.appName)
                                .id(model.permission) // fresh pulse/state per permission
                        }
                        if model.permission.mayRequireRelaunch, manager.relaunchAvailable { relaunchRow }
                    }
                }
            }
            .padding(.top, PPDesign.s8) // clear the transparent title bar's close button
            .permissionPilotTint(model.tint)
            .wholePointHeight()
        }

        /// These grants show up only after a relaunch, and the setup window that
        /// also offers one is out of the way while the helper is up.
        private var relaunchRow: some View {
            HStack {
                Text(ppLocalized("helper.alreadyOn"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(ppLocalized("relaunch.button")) { manager.quitAndReopen() }
                    .buttonStyle(HelperButtonStyle(isPrimary: false))
            }
            .padding([.horizontal, .bottom], PPDesign.s20)
        }

        private var grantedView: some View {
            VStack(spacing: PPDesign.s12) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(PPColor.granted)
                Text(ppFormat("helper.granted", model.appName, manager.info(for: model.permission).title))
                    .font(.headline)
                    .multilineTextAlignment(.center)
                Button(ppFormat("helper.returnToApp", model.appName), action: onReturn)
                    .buttonStyle(HelperButtonStyle(tint: model.tint))
            }
            .padding(PPDesign.s24)
            .frame(width: 420)
        }
    }
}

// MARK: - Whole-point sizing

extension View {
    /// The panel follows its content's preferred size (macOS 13+), but a window
    /// is whole points: content asking for 342.5 makes AppKit flip it between
    /// 342 and 343 until it throws ("more Update Constraints passes…").
    @ViewBuilder
    func wholePointHeight() -> some View {
        if #available(macOS 13.0, *) {
            WholePointHeight { self }
        } else {
            self   // sized once, not continuously
        }
    }
}

@available(macOS 13.0, *)
private struct WholePointHeight: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews.first?.sizeThatFits(proposal) ?? .zero
        return CGSize(width: size.width, height: size.height.rounded(.up))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: proposal)
    }
}
