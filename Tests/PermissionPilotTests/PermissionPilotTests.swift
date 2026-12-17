import XCTest
import SwiftUI
import AVFoundation
import CoreLocation
import Contacts
import EventKit
import Photos
import Speech
import CoreBluetooth
import UserNotifications
@testable import PermissionPilotCore
@testable import PermissionPilotUI
@testable import PermissionPilot

// NOTE: Live detection/request paths touch the real TCC database and require a
// signed `.app` plus user interaction, so they're intentionally not unit-tested.
// Coverage here is the pure mapping/decision layer (the highest-value surface).
final class PermissionPilotTests: XCTestCase {

    // MARK: Deep-link URL building

    func testDeepLinkAnchors() {
        let expected: [Permission: String] = [
            .accessibility:   "Privacy_Accessibility",
            .screenRecording: "Privacy_ScreenCapture",
            .inputMonitoring: "Privacy_ListenEvent",
            .fullDiskAccess:  "Privacy_AllFiles",
            .camera:          "Privacy_Camera",
            .microphone:      "Privacy_Microphone",
        ]
        for (permission, anchor) in expected {
            XCTAssertEqual(permission.settingsAnchor, anchor)
        }
    }

    func testDeepLinkURLFormat() {
        let url = SystemSettingsLink.url(for: .accessibility)
        XCTAssertEqual(
            url?.absoluteString,
            "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        )
        // Every permission produces a valid URL.
        for permission in Permission.allCases {
            XCTAssertNotNil(SystemSettingsLink.url(for: permission), "nil URL for \(permission)")
        }
    }

    func testAnchorsAreDistinct() {
        let anchors = Permission.allCases.map(\.settingsAnchor)
        XCTAssertEqual(Set(anchors).count, anchors.count, "anchors must be unique")
    }

    // MARK: Status mapping

    func testAVAuthorizationStatusMapping() {
        XCTAssertEqual(PermissionStatus.from(AVAuthorizationStatus.authorized), .granted)
        XCTAssertEqual(PermissionStatus.from(AVAuthorizationStatus.denied), .denied)
        XCTAssertEqual(PermissionStatus.from(AVAuthorizationStatus.restricted), .denied)
        XCTAssertEqual(PermissionStatus.from(AVAuthorizationStatus.notDetermined), .notDetermined)
    }

    func testStatusFlags() {
        XCTAssertTrue(PermissionStatus.granted.isGranted)
        XCTAssertFalse(PermissionStatus.denied.isGranted)
        XCTAssertTrue(PermissionStatus.denied.isActionable)
        XCTAssertFalse(PermissionStatus.granted.isActionable)
    }

    // MARK: Required-granted logic

    func testAllGranted() {
        let statuses: [Permission: PermissionStatus] = [
            .accessibility: .granted,
            .screenRecording: .granted,
            .camera: .denied,
        ]
        XCTAssertTrue(PermissionDecision.allGranted([.accessibility, .screenRecording], in: statuses))
        XCTAssertFalse(PermissionDecision.allGranted([.accessibility, .camera], in: statuses))
        // Empty list is vacuously granted.
        XCTAssertTrue(PermissionDecision.allGranted([], in: statuses))
    }

    func testGrantedCount() {
        let statuses: [Permission: PermissionStatus] = [
            .accessibility: .granted,
            .screenRecording: .granted,
            .inputMonitoring: .denied,
        ]
        XCTAssertEqual(
            PermissionDecision.grantedCount([.accessibility, .screenRecording, .inputMonitoring], in: statuses),
            2
        )
        // Missing keys count as not granted.
        XCTAssertEqual(PermissionDecision.grantedCount([.camera], in: statuses), 0)
    }

    // MARK: Metadata

    func testDefaultInfoIsComplete() {
        for permission in Permission.allCases {
            let info = permission.defaultInfo
            XCTAssertFalse(info.title.isEmpty, "empty title for \(permission)")
            XCTAssertFalse(info.reason.isEmpty, "empty reason for \(permission)")
            XCTAssertFalse(info.systemImage.isEmpty, "empty symbol for \(permission)")
        }
    }

    func testWizardConfigUsesLocalizedDefaults() {
        // Exercises the PermissionPilot module's Bundle.module via real defaults —
        // a missing resource would surface the key (e.g. "onboarding.done.title").
        let config = OnboardingConfiguration(appName: "Acme")
        XCTAssertEqual(config.doneTitle, "You're all set")
        XCTAssertEqual(config.resolvedWelcomeHeadline, "Welcome to Acme")
        XCTAssertEqual(
            config.resolvedDoneSubtitle,
            "Acme has everything it needs. You can change these anytime in System Settings."
        )
    }

    func testWizardStepOmission() {
        func steps(welcome: Bool, done: Bool) -> [OnboardingView.Step] {
            var c = OnboardingConfiguration(appName: "A")
            c.showsWelcomeStep = welcome
            c.showsDoneStep = done
            return OnboardingView.activeSteps(for: c)
        }
        XCTAssertEqual(steps(welcome: true, done: true), [.welcome, .permissions, .done])
        XCTAssertEqual(steps(welcome: false, done: true), [.permissions, .done])
        XCTAssertEqual(steps(welcome: true, done: false), [.welcome, .permissions])
        XCTAssertEqual(steps(welcome: false, done: false), [.permissions]) // permissions always present
    }

    func testDefaultInfoIsLocalized() {
        // Proves the .strings lookup resolves against the module bundle — a missing
        // resource would return the key itself ("permission.camera.title").
        XCTAssertEqual(Permission.camera.defaultInfo.title, "Camera")
        XCTAssertEqual(Permission.accessibility.defaultInfo.title,
                       Permission.accessibility.usesOverrideList ? "System & App Protection Override" : "Accessibility")
        XCTAssertEqual(Permission.fullDiskAccess.defaultInfo.reason,
                       "Read files across your Mac that are normally protected.")
        for p in Permission.allCases {
            XCTAssertFalse(p.defaultInfo.title.hasPrefix("permission."),
                           "\(p) title not localized (got the key back)")
        }
    }

    func testPromptCapability() {
        XCTAssertFalse(Permission.fullDiskAccess.canPromptInApp)
        XCTAssertTrue(Permission.camera.canPromptInApp)
        XCTAssertTrue(Permission.accessibility.canPromptInApp)
    }

    func testRelaunchHints() {
        // Input Monitoring and Screen Recording capture authorization per process
        // launch → relaunch required on all macOS versions (incl. 15+/26).
        XCTAssertTrue(Permission.inputMonitoring.mayRequireRelaunch)
        XCTAssertTrue(Permission.screenRecording.mayRequireRelaunch)
        // Accessibility re-evaluates trust live — no relaunch.
        XCTAssertFalse(Permission.accessibility.mayRequireRelaunch)
        XCTAssertFalse(Permission.camera.mayRequireRelaunch)
    }

    func testInfoPlistKeys() {
        XCTAssertEqual(Permission.camera.requiredInfoPlistKey, "NSCameraUsageDescription")
        XCTAssertEqual(Permission.microphone.requiredInfoPlistKey, "NSMicrophoneUsageDescription")
        XCTAssertNil(Permission.screenRecording.requiredInfoPlistKey)
    }

    // MARK: Implemented tiers

    func testImplementedFlag() {
        // Every permission is implemented now.
        XCTAssertTrue(Permission.allCases.allSatisfy(\.isImplemented))
        XCTAssertEqual(Permission.implemented.count, Permission.allCases.count)
        XCTAssertTrue(Permission.comingSoon.isEmpty)
        // Partition invariant: implemented ∪ comingSoon == allCases, and disjoint.
        XCTAssertEqual(Set(Permission.implemented).union(Permission.comingSoon),
                       Set(Permission.allCases))
        XCTAssertTrue(Set(Permission.implemented).isDisjoint(with: Permission.comingSoon))
    }

    func testDeepLinkOnlyTier() {
        // Deep-link-only permissions can't prompt in-app (handled like Full Disk Access).
        for p in [Permission.fullDiskAccess, .automation, .localNetwork] {
            XCTAssertFalse(p.canPromptInApp, "\(p) should be deep-link-only")
        }
        // Automation / Local Network have no detection API → unknown (no system call).
        XCTAssertEqual(PermissionProbe.status(for: .automation), .unknown)
        XCTAssertEqual(PermissionProbe.status(for: .localNetwork), .unknown)
    }

    func testEveryImplementedNonDeepLinkIsPromptable() {
        let deepLink: Set<Permission> = [.fullDiskAccess, .automation, .localNetwork]
        for p in Permission.implemented where !deepLink.contains(p) {
            XCTAssertTrue(p.canPromptInApp, "\(p) should be promptable")
        }
    }

    // MARK: Mandatory Info.plist keys

    func testPromptBasedPermissionsHaveMandatoryKey() {
        // Requesting any of these without its usage string crashes the host.
        let needKeys: [Permission] = [.camera, .microphone, .bluetooth, .location,
                                      .contacts, .photos, .speechRecognition,
                                      .calendars, .reminders]
        for p in needKeys {
            XCTAssertNotNil(p.requiredInfoPlistKey, "\(p) must declare its usage key")
        }
    }

    func testPermissionsWithoutMandatoryKey() {
        // These never crash without a key → no mandatory key.
        for p in [Permission.accessibility, .screenRecording, .inputMonitoring,
                  .notifications, .fullDiskAccess, .automation, .localNetwork] {
            XCTAssertNil(p.requiredInfoPlistKey, "\(p) should have no mandatory key")
        }
    }

    func testCalendarsRemindersKeyIsVersioned() {
        if #available(macOS 14.0, *) {
            XCTAssertEqual(Permission.calendars.requiredInfoPlistKey, "NSCalendarsFullAccessUsageDescription")
            XCTAssertEqual(Permission.reminders.requiredInfoPlistKey, "NSRemindersFullAccessUsageDescription")
        } else {
            XCTAssertEqual(Permission.calendars.requiredInfoPlistKey, "NSCalendarsUsageDescription")
            XCTAssertEqual(Permission.reminders.requiredInfoPlistKey, "NSRemindersUsageDescription")
        }
    }

    // MARK: Framework status mappers (pure)

    func testCLAuthorizationStatusMapping() {
        // macOS exposes only `.authorizedAlways` (`.authorizedWhenInUse` is iOS-only).
        XCTAssertEqual(PermissionStatus.from(CLAuthorizationStatus.authorizedAlways), .granted)
        XCTAssertEqual(PermissionStatus.from(CLAuthorizationStatus.denied), .denied)
        XCTAssertEqual(PermissionStatus.from(CLAuthorizationStatus.restricted), .denied)
        XCTAssertEqual(PermissionStatus.from(CLAuthorizationStatus.notDetermined), .notDetermined)
    }

    func testCNAuthorizationStatusMapping() {
        XCTAssertEqual(PermissionStatus.from(CNAuthorizationStatus.authorized), .granted)
        XCTAssertEqual(PermissionStatus.from(CNAuthorizationStatus.denied), .denied)
        XCTAssertEqual(PermissionStatus.from(CNAuthorizationStatus.restricted), .denied)
        XCTAssertEqual(PermissionStatus.from(CNAuthorizationStatus.notDetermined), .notDetermined)
    }

    func testPHAuthorizationStatusMapping() {
        XCTAssertEqual(PermissionStatus.from(PHAuthorizationStatus.authorized), .granted)
        XCTAssertEqual(PermissionStatus.from(PHAuthorizationStatus.limited), .granted)
        XCTAssertEqual(PermissionStatus.from(PHAuthorizationStatus.denied), .denied)
        XCTAssertEqual(PermissionStatus.from(PHAuthorizationStatus.restricted), .denied)
        XCTAssertEqual(PermissionStatus.from(PHAuthorizationStatus.notDetermined), .notDetermined)
    }

    func testSpeechAuthorizationStatusMapping() {
        XCTAssertEqual(PermissionStatus.from(SFSpeechRecognizerAuthorizationStatus.authorized), .granted)
        XCTAssertEqual(PermissionStatus.from(SFSpeechRecognizerAuthorizationStatus.denied), .denied)
        XCTAssertEqual(PermissionStatus.from(SFSpeechRecognizerAuthorizationStatus.restricted), .denied)
        XCTAssertEqual(PermissionStatus.from(SFSpeechRecognizerAuthorizationStatus.notDetermined), .notDetermined)
    }

    func testBluetoothAuthorizationMapping() {
        XCTAssertEqual(PermissionStatus.from(CBManagerAuthorization.allowedAlways), .granted)
        XCTAssertEqual(PermissionStatus.from(CBManagerAuthorization.denied), .denied)
        XCTAssertEqual(PermissionStatus.from(CBManagerAuthorization.restricted), .denied)
        XCTAssertEqual(PermissionStatus.from(CBManagerAuthorization.notDetermined), .notDetermined)
    }

    func testNotificationAuthorizationMapping() {
        XCTAssertEqual(PermissionStatus.from(UNAuthorizationStatus.authorized), .granted)
        XCTAssertEqual(PermissionStatus.from(UNAuthorizationStatus.provisional), .granted)
        XCTAssertEqual(PermissionStatus.from(UNAuthorizationStatus.denied), .denied)
        XCTAssertEqual(PermissionStatus.from(UNAuthorizationStatus.notDetermined), .notDetermined)
    }

    func testEventKitAuthorizationMapping() {
        XCTAssertEqual(PermissionStatus.from(EKAuthorizationStatus.denied), .denied)
        XCTAssertEqual(PermissionStatus.from(EKAuthorizationStatus.restricted), .denied)
        XCTAssertEqual(PermissionStatus.from(EKAuthorizationStatus.notDetermined), .notDetermined)
        if #available(macOS 14.0, *) {
            XCTAssertEqual(PermissionStatus.from(EKAuthorizationStatus.fullAccess), .granted)
            XCTAssertEqual(PermissionStatus.from(EKAuthorizationStatus.writeOnly), .granted)
        } else {
            XCTAssertEqual(PermissionStatus.from(EKAuthorizationStatus.authorized), .granted)
        }
    }

    // MARK: Relauncher decisions (pure — regression tests for the sandbox-safe relaunch)

    func testSandboxDecisionEntitlementIsAuthoritative() {
        // Entitlement present → decide from it; the home path must be ignored.
        XCTAssertTrue(Relauncher.sandboxDecision(entitlementValue: true, homePath: "/Users/x"))
        XCTAssertFalse(Relauncher.sandboxDecision(
            entitlementValue: false,
            homePath: "/Users/x/Library/Containers/com.x.app/Data"))
        // CFBoolean/NSNumber form, as actually returned by SecTaskCopyValueForEntitlement.
        XCTAssertTrue(Relauncher.sandboxDecision(entitlementValue: NSNumber(value: true),
                                                 homePath: "/Users/x"))
        XCTAssertFalse(Relauncher.sandboxDecision(entitlementValue: NSNumber(value: false),
                                                  homePath: "/Users/x"))
    }

    func testSandboxDecisionFallsBackToContainerHome() {
        // Signature unreadable (nil) → container-home heuristic.
        XCTAssertTrue(Relauncher.sandboxDecision(
            entitlementValue: nil,
            homePath: "/Users/x/Library/Containers/com.x.app/Data"))
        XCTAssertFalse(Relauncher.sandboxDecision(entitlementValue: nil, homePath: "/Users/x"))
    }

    func testMultipleInstancesProhibitedPlistForms() {
        // Launch Services honors Bool and string forms.
        XCTAssertTrue(Relauncher.prohibitsMultipleInstances(true))
        XCTAssertTrue(Relauncher.prohibitsMultipleInstances("YES"))
        XCTAssertTrue(Relauncher.prohibitsMultipleInstances("true"))
        XCTAssertFalse(Relauncher.prohibitsMultipleInstances(false))
        XCTAssertFalse(Relauncher.prohibitsMultipleInstances("NO"))
        XCTAssertFalse(Relauncher.prohibitsMultipleInstances("false"))
        XCTAssertFalse(Relauncher.prohibitsMultipleInstances(nil))
    }

    func testRelaunchPossibleMatrix() {
        // Only sandboxed + LSMultipleInstancesProhibited has no relaunch path.
        XCTAssertTrue(Relauncher.relaunchPossible(sandboxed: false, multipleInstancesProhibited: false))
        XCTAssertTrue(Relauncher.relaunchPossible(sandboxed: false, multipleInstancesProhibited: true))  // shell helper
        XCTAssertTrue(Relauncher.relaunchPossible(sandboxed: true, multipleInstancesProhibited: false))  // LaunchServices
        XCTAssertFalse(Relauncher.relaunchPossible(sandboxed: true, multipleInstancesProhibited: true))  // stay running
    }

    // MARK: Manual-add helper (pure placement + Finder reuse decisions)

    func testHelperDocksRightOfSettingsWhenItFits() {
        let visible = CGRect(x: 0, y: 0, width: 1800, height: 1100)
        let settings = CGRect(x: 400, y: 300, width: 700, height: 600)
        let origin = ManualAddHelper.dockedOrigin(panel: CGSize(width: 420, height: 320),
                                                  beside: settings, within: visible)
        XCTAssertEqual(origin, CGPoint(x: 1112, y: 580)) // right edge + 12, top-aligned
    }

    func testHelperDocksLeftWhenRightSideIsFull() {
        let visible = CGRect(x: 0, y: 0, width: 1600, height: 1000)
        let settings = CGRect(x: 1000, y: 200, width: 580, height: 600)
        let origin = ManualAddHelper.dockedOrigin(panel: CGSize(width: 420, height: 320),
                                                  beside: settings, within: visible)
        XCTAssertEqual(origin, CGPoint(x: 568, y: 480))
    }

    func testHelperOverlapsAndStaysOnScreenWhenNeitherSideFits() {
        let visible = CGRect(x: 0, y: 25, width: 1000, height: 800)
        let settings = CGRect(x: 100, y: 25, width: 850, height: 800) // top at visible.maxY
        let panel = CGSize(width: 420, height: 320)
        let origin = ManualAddHelper.dockedOrigin(panel: panel, beside: settings, within: visible)
        XCTAssertEqual(origin.x, 1000 - 420 - 12)
        XCTAssertEqual(origin.y, 825 - 320)
        XCTAssertTrue(visible.contains(CGRect(origin: origin, size: panel)))
    }

    func testHelperClampsBelowAShortSettingsWindow() {
        // Settings window near the bottom: top-aligning would push the panel off screen.
        let visible = CGRect(x: 0, y: 0, width: 2000, height: 1000)
        let settings = CGRect(x: 200, y: 0, width: 600, height: 200)
        let origin = ManualAddHelper.dockedOrigin(panel: CGSize(width: 420, height: 320),
                                                  beside: settings, within: visible)
        XCTAssertEqual(origin.y, 0)
    }

    func testFinderRevealReusesOnlyWhileItsWindowIsOpen() {
        XCTAssertFalse(FinderReveal.shouldRefront(tracked: [], onScreen: [1, 2]))  // never revealed
        XCTAssertTrue(FinderReveal.shouldRefront(tracked: [7], onScreen: [3, 7]))  // still open
        XCTAssertFalse(FinderReveal.shouldRefront(tracked: [7], onScreen: [3]))    // user closed it
        XCTAssertFalse(FinderReveal.shouldRefront(tracked: [7], onScreen: []))     // Finder has no windows
    }

    func testRequestListsAppOnlyWhereMacOSCan() {
        // Manual-add panes whose request API adds the app to the list — the
        // helper tells the user to just flip the switch there.
        for permission in [Permission.accessibility, .screenRecording, .inputMonitoring] {
            XCTAssertTrue(permission.supportsManualAdd && permission.canPromptInApp, "\(permission)")
        }
        // Full Disk Access: manual-add, but no API — user must drag it in.
        XCTAssertTrue(Permission.fullDiskAccess.supportsManualAdd)
        XCTAssertFalse(Permission.fullDiskAccess.canPromptInApp)
    }

    func testSystemPromptDetection() {
        typealias W = SystemPromptWatch.WindowSample
        let baseline: Set<CGWindowID> = [1, 2, 19679]
        func detect(_ current: [W]) -> Set<CGWindowID> {
            SystemPromptWatch.promptWindows(baseline: baseline, current: current)
        }
        // The real TCC alert (macOS 27): a NORMAL-layer window from universalAccessAuthWarn.
        // Missing it (0.3.0 only looked above layer 0) is what stranded the prompt.
        XCTAssertEqual(detect([W(id: 9, layer: 0, ownerName: "universalAccessAuthWarn")]), [9])
        XCTAssertEqual(detect([W(id: 9, layer: 0, ownerName: "UserNotificationCenter")]), [9])
        // A prompt host window already on screen before the request → not a new prompt.
        XCTAssertTrue(detect([W(id: 19679, layer: 0, ownerName: "universalAccessAuthWarn")]).isEmpty)
        // A Spaces switch brings menu bars and other apps' windows on screen at
        // once (seen live with ~29 windows) — none of them is a prompt.
        XCTAssertTrue(detect([W(id: 17491, layer: 24, ownerName: "Window Server"),
                              W(id: 17742, layer: 24, ownerName: "MenuBarAgent"),
                              W(id: 15176, layer: 0, ownerName: "Google Chrome"),
                              W(id: 10, layer: 0, ownerName: "System Settings"),
                              W(id: 12, layer: 3, ownerName: "Acme")]).isEmpty)
        // …and with the prompt among them, only the prompt is picked.
        XCTAssertEqual(detect([W(id: 17491, layer: 24, ownerName: "Window Server"),
                               W(id: 19680, layer: 0, ownerName: "universalAccessAuthWarn")]), [19680])
    }

    func testPromptWaitIsLongerWhenLikely() {
        XCTAssertGreaterThan(SystemPromptWatch.detectWindow(promptLikely: true),
                             SystemPromptWatch.detectWindow(promptLikely: false))
    }

    // MARK: Manager

    @MainActor
    func testManagerDedupesOptional() {
        let manager = PermissionManager(
            required: [.accessibility, .screenRecording],
            optional: [.screenRecording, .camera], // screenRecording overlaps required
            pollInterval: 9_999
        )
        XCTAssertEqual(manager.optional, [.camera])
        XCTAssertEqual(manager.allPermissions, [.accessibility, .screenRecording, .camera])
        manager.stopMonitoring()
    }

    @MainActor
    func testManagerInfoOverride() {
        let custom = PermissionInfo(title: "Custom", reason: "Why custom", systemImage: "star")
        let manager = PermissionManager(
            required: [.accessibility],
            infoOverrides: [.accessibility: custom],
            pollInterval: 9_999
        )
        XCTAssertEqual(manager.info(for: .accessibility), custom)
        // Non-overridden permission falls back to the default.
        XCTAssertEqual(manager.info(for: .camera), Permission.camera.defaultInfo)
        manager.stopMonitoring()
    }

    // MARK: System & App Protection Override (macOS 27.3+)

    func testFullControlNeedsPostingAccess() {
        typealias D = PermissionDecision
        // "Choose Apps" on 27.3: trusted, but no posting access.
        XCTAssertEqual(D.accessibility(trusted: true, canPostEvents: false, needsFullControl: true), .denied)
        XCTAssertEqual(D.accessibility(trusted: true, canPostEvents: true, needsFullControl: true), .granted)
        XCTAssertEqual(D.accessibility(trusted: false, canPostEvents: true, needsFullControl: true), .denied)
        // Apps that don't need it, and every macOS before 27.3: unchanged.
        XCTAssertEqual(D.accessibility(trusted: true, canPostEvents: false, needsFullControl: false), .granted)
        XCTAssertEqual(D.accessibility(trusted: false, canPostEvents: false, needsFullControl: false), .denied)
    }

    func testOverrideListIsOnlyForAccessibility() {
        for permission in Permission.allCases where permission != .accessibility {
            XCTAssertFalse(permission.usesOverrideList, "\(permission)")
        }
    }

    func testRightAfterAGrantAsksForRelaunchNotAWarning() {
        typealias D = PermissionDecision
        // Just allowed: "Choose Apps" and full control look the same until relaunch.
        XCTAssertEqual(D.fullControlIssue(trusted: true, status: .denied, trustedSinceLaunch: false), .relaunchNeeded)
        // Trusted ever since launch and still not enough: chosen apps only.
        XCTAssertEqual(D.fullControlIssue(trusted: true, status: .denied, trustedSinceLaunch: true), .chosenAppsOnly)
        XCTAssertNil(D.fullControlIssue(trusted: true, status: .granted, trustedSinceLaunch: true))
        XCTAssertNil(D.fullControlIssue(trusted: false, status: .denied, trustedSinceLaunch: true))
    }

    @MainActor
    func testRelaunchIsOfferedOnlyWhenItCanHelp() {
        func suggested(_ issue: FullControlIssue?) -> Bool {
            PermissionManager(required: [.accessibility], statuses: [.accessibility: .denied],
                              needsFullControl: true, fullControlIssue: issue).relaunchSuggested
        }
        XCTAssertTrue(suggested(.relaunchNeeded))
        XCTAssertFalse(suggested(.chosenAppsOnly), "reopening doesn't fix Choose Apps")
        XCTAssertFalse(suggested(nil))
    }

    @MainActor
    func testInputMonitoringComesWithFullControl() {
        func comes(_ accessibility: PermissionStatus, _ input: PermissionStatus = .denied, full: Bool = true,
                   _ permission: Permission = .inputMonitoring) -> Bool {
            PermissionManager(required: [.accessibility, .inputMonitoring], optional: [.screenRecording],
                              statuses: [.accessibility: accessibility, .inputMonitoring: input],
                              needsFullControl: full).comesWithAccessibility(permission)
        }
        XCTAssertEqual(comes(.denied), Permission.accessibility.usesOverrideList, "macOS 27.3+ only")
        XCTAssertFalse(comes(.granted), "didn't come along: has to be allowed by itself")
        XCTAssertFalse(comes(.denied, .granted))
        XCTAssertFalse(comes(.denied, full: false))
        XCTAssertFalse(comes(.denied, .denied, full: true, .screenRecording))
    }

    func testButtonTextReadsOnItsFill() {
        XCTAssertEqual(HelperButtonStyle.textColor(on: NSColor(srgbRed: 0.2, green: 0.79, blue: 0.56, alpha: 1)), .black)
        XCTAssertEqual(HelperButtonStyle.textColor(on: NSColor(srgbRed: 0, green: 0.48, blue: 1, alpha: 1)), .white)
    }

    /// macOS 27.3 has no drag and drop in any privacy list, not only Accessibility.
    func testNoDragOnceListsOnlyHavePlus() {
        XCTAssertEqual(Permission.listsAcceptDrag, !Permission.accessibility.usesOverrideList)
        XCTAssertEqual(Permission.fullDiskAccess.linkOpensList, Permission.listsAcceptDrag)
        XCTAssertTrue(Permission.screenRecording.linkOpensList && Permission.inputMonitoring.linkOpensList)
    }

    func testShortcutIsShownAsSeparateKeys() {
        func caps(_ keys: String) -> [String] { OnboardingConfiguration.Shortcut(keys: keys, title: "").keyCaps }
        XCTAssertEqual(caps("⇧⌘L"), ["⇧", "⌘", "L"])
        XCTAssertEqual(caps("⌃⌥F5"), ["⌃", "⌥", "F5"])
        XCTAssertEqual(caps("Space"), ["Space"])
    }

    func testOverrideStepFollowsSettingsSheets() {
        func step(_ sheets: CGSize...) -> OverrideStep? { .showing(sheets: sheets) }
        // Sizes measured on 27.3 (26C62).
        XCTAssertEqual(step(), .add)
        XCTAssertEqual(step(CGSize(width: 540, height: 338)), .choose)
        XCTAssertEqual(step(CGSize(width: 540, height: 795)), .approve)
        XCTAssertEqual(step(CGSize(width: 460, height: 343)), .wrongList)
        // The password comes on top of either; it showed the wrong one.
        let password = CGSize(width: 260, height: 273)
        XCTAssertEqual(step(password, CGSize(width: 460, height: 343)), .wrongList)
        XCTAssertEqual(step(password, CGSize(width: 540, height: 795)), .approve)
        XCTAssertNil(step(password), "stay where we are")

        let main = CGRect(x: 206, y: 90, width: 740, height: 859)
        XCTAssertEqual(ManualAddHelper.mainWindow(of: [CGRect(x: 306, y: 90, width: 540, height: 900), main]), main)
        XCTAssertNil(ManualAddHelper.mainWindow(of: []))
    }

    func testOverrideStepTrackerMovesOnlyWhenSettled() {
        var tracker = OverrideStepTracker()
        func feed(_ seen: OverrideStep?, _ times: Int) -> [OverrideStep] {
            (0..<times).compactMap { _ in tracker.update(seen) }
        }
        XCTAssertEqual(feed(.add, 10), [], "already there: Next must not be undone")
        XCTAssertEqual(feed(.choose, 1), [], "still animating")
        XCTAssertEqual(feed(.choose, 5), [.choose], "once")
        XCTAssertEqual(feed(.add, 3), [], "between two sheets")
        XCTAssertEqual(feed(.approve, 2), [.approve])
        XCTAssertEqual(feed(nil, 10), [])
        XCTAssertEqual(feed(.add, 6), [.add], "canceled")
    }

    /// The red warning must not come as a surprise: System Settings opens only
    /// after the user read about it, and asking again doesn't start over.
    @MainActor
    func testRedWarningIsAnnouncedFirst() {
        _ = NSApplication.shared
        func firstStep(full: Bool, issue: FullControlIssue? = nil) -> OverrideStep? {
            let manager = PermissionManager(required: [.accessibility, .inputMonitoring],
                                            statuses: [.accessibility: .denied, .inputMonitoring: .denied],
                                            needsFullControl: full, fullControlIssue: issue)
            ManualAddHelper.request(.accessibility, manager: manager, appName: "Acme")
            defer { ManualAddHelper.close() }
            let step = ManualAddHelper.currentStep
            if step == .intro {
                ManualAddHelper.startCurrent()
                XCTAssertEqual(ManualAddHelper.currentStep, .add)
                ManualAddHelper.request(.accessibility, manager: manager, appName: "Acme")
                XCTAssertEqual(ManualAddHelper.currentStep, .add)
            }
            return step
        }
        XCTAssertEqual(firstStep(full: true), Permission.accessibility.usesOverrideList ? .intro : .add)
        XCTAssertEqual(firstStep(full: true, issue: .chosenAppsOnly), .add)
        XCTAssertEqual(firstStep(full: false), .add)
    }

    @MainActor
    func testSetupContinuesWhereItWas() {
        XCTAssertEqual(OnboardingPresenter.initialStep(allGranted: false, started: false, underWay: false), .welcome)
        XCTAssertEqual(OnboardingPresenter.initialStep(allGranted: false, started: true, underWay: true), .permissions)
        XCTAssertEqual(OnboardingPresenter.initialStep(allGranted: true, started: true, underWay: true), .done)
        XCTAssertEqual(OnboardingPresenter.initialStep(allGranted: true, started: true, underWay: false), .welcome)
    }

    @MainActor
    func testSetupIsUnderWayUntilClosed() throws {
        _ = NSApplication.shared
        defer { OnboardingState.isUnderWay = false }
        let manager = PermissionManager(required: [.inputMonitoring], statuses: [.inputMonitoring: .denied])
        let presenter = OnboardingPresenter.present(
            manager: manager, configuration: OnboardingConfiguration(appName: "Acme"))
        XCTAssertTrue(OnboardingState.isUnderWay)
        presenter.close()
        XCTAssertFalse(OnboardingState.isUnderWay)

        // Quitting closes the windows too, after this notification. Setup must
        // go on when the app reopens, or its last step never shows.
        let quitting = OnboardingPresenter.present(
            manager: manager, configuration: OnboardingConfiguration(appName: "Acme Quit"))
        let window = try XCTUnwrap(NSApp.windows.first { $0.title == "Acme Quit" })
        NotificationCenter.default.post(name: NSApplication.willTerminateNotification, object: NSApp)
        window.close()
        XCTAssertTrue(OnboardingState.isUnderWay)
        quitting.close()
    }

    /// The setup window covered System Settings; it steps aside for the helper
    /// and has to come back however the helper goes away.
    @MainActor
    func testSetupWindowStepsAsideForHelper() throws {
        _ = NSApplication.shared
        let manager = PermissionManager(required: [.inputMonitoring], statuses: [.inputMonitoring: .denied])
        let presenter = OnboardingPresenter.present(
            manager: manager, configuration: OnboardingConfiguration(appName: "Acme"))
        defer { presenter.close() }
        let window = try XCTUnwrap(NSApp.windows.first { !($0 is NSPanel) && $0.title == "Acme" })
        XCTAssertTrue(window.isVisible)

        ManualAddHelper.show(manager: manager, permission: .inputMonitoring, appName: "Acme")
        XCTAssertFalse(window.isVisible)
        ManualAddHelper.close()
        XCTAssertTrue(window.isVisible)

        // Closed with its own close button.
        ManualAddHelper.show(manager: manager, permission: .inputMonitoring, appName: "Acme")
        try XCTUnwrap(NSApp.windows.first { $0 is NSPanel && $0.title == "Set up Acme" && $0.isVisible }).performClose(nil)
        XCTAssertTrue(window.isVisible)

        // Closing setup closes the helper and doesn't bring the window back.
        ManualAddHelper.show(manager: manager, permission: .inputMonitoring, appName: "Acme")
        presenter.close()
        XCTAssertFalse(ManualAddHelper.isShowing)
        XCTAssertFalse(window.isVisible)
    }

    /// Windows are whole points. Content asking for e.g. 342.5 made AppKit resize
    /// the helper between 342 and 343 until it threw and the host app crashed.
    @MainActor
    func testHelperContentIsWholePoints() throws {
        guard #available(macOS 13.0, *) else { throw XCTSkip("sized once before macOS 13") }
        _ = NSApplication.shared
        let content = Color.clear.frame(width: 420, height: 342.5).wholePointHeight()
        XCTAssertEqual(NSHostingController(rootView: content).sizeThatFits(in: CGSize(width: 420, height: 1000)),
                       CGSize(width: 420, height: 343))
    }

    /// The helper has no text field: if a click makes it key, the user's typing
    /// in System Settings (or anywhere else) only beeps until it's closed.
    @MainActor
    func testHelperClickDoesNotTakeKeyboard() throws {
        _ = NSApplication.shared
        let manager = PermissionManager(required: [.accessibility], statuses: [.accessibility: .denied])
        ManualAddHelper.show(manager: manager, permission: .accessibility, appName: "Acme")
        defer { ManualAddHelper.close() }
        let panel = try XCTUnwrap(NSApp.windows.first { $0 is NSPanel && $0.title == "Set up Acme" })
        panel.layoutIfNeeded()

        for y in stride(from: 20, to: panel.frame.height, by: 40) {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = try XCTUnwrap(NSEvent.mouseEvent(
                    with: type, location: NSPoint(x: 400, y: y), modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                    context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
                panel.sendEvent(event)
            }
            XCTAssertFalse(panel.isKeyWindow, "a click at y=\(y) took the keyboard")
        }
    }
}
