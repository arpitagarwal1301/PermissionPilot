import SwiftUI
import PermissionPilotCore

/// A single permission row: icon tile + SF Symbol, bold name + one-line reason,
/// and a trailing state — green ✓ "Granted", a blue "Enable" action, or a dimmed
/// "Coming soon" for not-yet-implemented permissions.
///
/// Status is never conveyed by color alone: the granted state always pairs the
/// green check with the word "Granted", and the row's accessibility label spells
/// the state out for VoiceOver.
public struct PermissionRow: View {
    @ObservedObject private var manager: PermissionManager
    private let permission: Permission
    private let reasonOverride: String?

    @Environment(\.colorScheme) private var scheme
    @Environment(\.permissionPilotTint) private var tint
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    @State private var showsDragHelp = false

    public init(
        manager: PermissionManager,
        permission: Permission,
        reasonOverride: String? = nil
    ) {
        self.manager = manager
        self.permission = permission
        self.reasonOverride = reasonOverride
    }

    private var info: PermissionInfo { manager.info(for: permission) }
    private var reason: String {
        if permission == .accessibility, let issue = manager.fullControlIssue {
            return issue.message(appName: Bundle.main.permissionPilotAppName)
        }
        return reasonOverride ?? info.reason
    }
    /// Allowed, but for chosen apps only: not a first "Enable" any more.
    private var needsFix: Bool { permission == .accessibility && manager.fullControlIssue == .chosenAppsOnly }
    private var status: PermissionStatus { manager.status(for: permission) }
    private var isGranted: Bool { status == .granted }
    private var isComingSoon: Bool { !permission.isImplemented }

    public var body: some View {
        HStack(spacing: PPDesign.rowIconTextGap) {
            iconTile
            VStack(alignment: .leading, spacing: PPDesign.s4 / 2) {
                Text(info.title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                Text(reason)
                    .font(.subheadline)
                    .foregroundStyle(needsFix ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: PPDesign.s12)
            trailing
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: isGranted)
        }
        .frame(minHeight: PPDesign.rowHeight)
        .opacity(isComingSoon ? 0.55 : 1)
        .help(isComingSoon ? ppFormat("help.comingSoonSuffix", reason) : reason)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text("\(info.title). \(reason)"))
        .accessibilityValue(Text(accessibilityStateText))
        .accessibilityHint(actionable ? Text(ppLocalized("a11y.activateHint")) : Text(""))
        // Combining children flattens the trailing Button away, so restore the
        // button trait + activation on the row itself for VoiceOver / keyboard.
        .accessibilityAddTraits(actionable ? .isButton : [])
        .accessibilityAction { if actionable { enable() } }
    }

    /// Whether the row offers a real "Enable" action (implemented + not granted).
    private var actionable: Bool { !isComingSoon && !isGranted && !isIncluded }
    private var isIncluded: Bool { manager.comesWithAccessibility(permission) }

    // MARK: Pieces

    private var iconTile: some View {
        RoundedRectangle(cornerRadius: PPDesign.iconTileRadius, style: .continuous)
            .fill(PPColor.iconTile(scheme))
            .frame(width: PPDesign.iconTileSize, height: PPDesign.iconTileSize)
            .overlay(
                Image(systemName: info.systemImage)
                    .font(.system(size: 18, weight: .regular))
                    .foregroundStyle(.primary)
            )
            .accessibilityHidden(true)
    }

    @ViewBuilder
    private var trailing: some View {
        if isComingSoon {
            HStack(spacing: PPDesign.s8) {
                Text(ppLocalized("state.comingSoon"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, PPDesign.s8)
                    .padding(.vertical, 3)
                    .background(Capsule().strokeBorder(PPColor.separator))
                if let url = permission.documentationURL {
                    Button { openURL(url) } label: {
                        Image(systemName: "info.circle")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help(ppFormat("help.docs", info.title))
                    .accessibilityLabel(ppFormat("a11y.learnMore", info.title))
                }
            }
        } else if isGranted {
            HStack(spacing: PPDesign.s4 + 2) {
                Image(systemName: "checkmark.circle.fill")
                Text(ppLocalized("state.granted")).fontWeight(.semibold)
            }
            .font(.subheadline)
            .foregroundStyle(PPColor.granted)
        } else if isIncluded {
            Text(ppLocalized("state.included"))
                .font(.subheadline)
                .foregroundStyle(.secondary)
        } else {
            // Manual-add panes get the floating helper (see enable()); the
            // rest get the adaptive popover — a "request access" guide for
            // Camera/Mic, a deep-link guide for Automation/Local Network.
            Button(ppLocalized(needsFix ? "action.fix" : "action.enable"), action: enable)
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .applyingPermissionPilotTint(tint)
                .popover(isPresented: $showsDragHelp, arrowEdge: .bottom) {
                    DragToAuthorizeView(manager: manager, permission: permission)
                }
        }
    }

    private func enable() {
        if permission.supportsManualAdd {
            manager.request(permission)
            ManualAddHelper.show(manager: manager, permission: permission,
                                 tint: tint, colorScheme: scheme)
        } else {
            showsDragHelp = true
        }
    }

    private var accessibilityStateText: String {
        if isComingSoon { return ppLocalized("state.comingSoon") }
        if isIncluded { return ppLocalized("state.included") }
        switch status {
        case .granted:                  return ppLocalized("state.granted")
        case .denied, .notDetermined:   return ppLocalized("state.notEnabled")
        case .unknown:                  return ppLocalized("state.unavailable")
        }
    }
}

extension FullControlIssue {
    func message(appName: String) -> String {
        switch self {
        case .relaunchNeeded: return ppFormat("override.relaunch", appName)
        case .chosenAppsOnly: return ppFormat("override.limited", appName)
        }
    }
}
