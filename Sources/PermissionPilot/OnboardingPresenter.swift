import SwiftUI
import AppKit
import PermissionPilotCore
import PermissionPilotUI

/// Presents ``OnboardingView`` in a real, titled `NSWindow` — so the OS provides
/// genuine window chrome (traffic lights), not a drawn imitation.
///
/// The presenter retains itself while visible, so callers don't have to hold a
/// reference. It releases on Finish or when the window closes.
@MainActor
public final class OnboardingPresenter: NSObject, NSWindowDelegate {

    private static var active: OnboardingPresenter?
    private var window: NSWindow?
    private var onFinish: (() -> Void)?

    /// Presents the wizard in a centered window and brings the app forward.
    @discardableResult
    public static func present(
        manager: PermissionManager,
        configuration: OnboardingConfiguration,
        onFinish: (() -> Void)? = nil
    ) -> OnboardingPresenter {
        active?.close()
        let presenter = OnboardingPresenter()
        presenter.onFinish = onFinish
        presenter.show(manager: manager, configuration: configuration)
        active = presenter
        return presenter
    }

    private func show(manager: PermissionManager, configuration: OnboardingConfiguration) {
        let root = OnboardingView(
            manager: manager, configuration: configuration,
            initialStep: Self.initialStep(
                allGranted: manager.allRequiredGranted,
                started: manager.grantedCount() > 0 || manager.fullControlIssue != nil,
                underWay: OnboardingState.isUnderWay),
            onFinish: { [weak self] in self?.handleFinish() },
            onDoneAction: { [weak self] in
                self?.close()
                configuration.doneAction?.handler()
            })
        OnboardingState.isUnderWay = true
        let hosting = NSHostingController(rootView: root)
        let window = NSWindow(contentViewController: hosting)
        // ARC owns `window` via the strong property; disable AppKit's
        // close-time release to avoid a double-free when the wizard closes.
        window.isReleasedWhenClosed = false
        window.title = configuration.appName
        // Pin the window appearance when the host forces a theme; nil follows system.
        if let scheme = configuration.colorScheme {
            window.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        }
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.styleMask = [.titled, .closable, .miniaturizable, .fullSizeContentView]
        window.isMovableByWindowBackground = true
        window.setContentSize(NSSize(width: PPDesign.windowWidth, height: PPDesign.windowHeight))
        window.delegate = self
        window.center()
        self.window = window
        NotificationCenter.default.addObserver(
            self, selector: #selector(appWillTerminate), name: NSApplication.willTerminateNotification, object: nil)

        // Next to System Settings there's no room for both: while the helper is
        // up, the wizard steps aside, and comes back when the helper is done.
        ManualAddHelper.onVisibilityChange = { [weak self] showing in
            if showing { self?.window?.orderOut(nil) } else { self?.front() }
        }
        // Reopened to find "Choose Apps" was picked: carry on where the user is.
        if manager.fullControlIssue == .chosenAppsOnly, ManualAddHelper.isSettingsOpen {
            ManualAddHelper.show(manager: manager, permission: .accessibility,
                                 tint: configuration.tint, colorScheme: configuration.colorScheme)
            return
        }
        window.makeKeyAndOrderFront(nil)
        // Cooperative activation (macOS 14+) can deny activate() — e.g. right
        // after a quit-and-reopen handoff, when the requesting instance has
        // already exited. orderFrontRegardless() shows the wizard even then.
        window.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Already under way (e.g. the app just reopened after a grant): go straight
    /// to the checklist or, if that was the last one, to the end.
    static func initialStep(allGranted: Bool, started: Bool, underWay: Bool) -> OnboardingView.Step {
        if allGranted { return underWay ? .done : .welcome }
        return started ? .permissions : .welcome
    }

    private func handleFinish() {
        let callback = onFinish
        close()
        callback?()
    }

    /// Brings an already-presented wizard back to the user: deminiaturizes,
    /// re-fronts, and activates the app. No-op once the window has closed.
    /// Hosts that keep a (weak) reference should call this instead of
    /// re-presenting — `NSApp.activate` alone neither deminiaturizes nor
    /// reorders an existing window.
    public func front() {
        guard let window else { return }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Closes the wizard window and releases the presenter.
    public func close() {
        if window != nil { OnboardingState.isUnderWay = false }
        ManualAddHelper.onVisibilityChange = nil
        ManualAddHelper.close()
        window?.delegate = nil
        window?.close()
        window = nil
        if OnboardingPresenter.active === self {
            OnboardingPresenter.active = nil
        }
    }

    /// Quitting closes every window. That's not the user closing setup: when the
    /// app reopens for a permission, setup has to go on where it was.
    @objc private func appWillTerminate() {
        window?.delegate = nil
        ManualAddHelper.onVisibilityChange = nil
    }

    // MARK: NSWindowDelegate

    public func windowWillClose(_ notification: Notification) {
        OnboardingState.isUnderWay = false
        ManualAddHelper.onVisibilityChange = nil
        ManualAddHelper.close()
        window = nil
        if OnboardingPresenter.active === self {
            OnboardingPresenter.active = nil
        }
    }
}
