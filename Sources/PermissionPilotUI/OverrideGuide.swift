import SwiftUI
import AppKit
import PermissionPilotCore

/// The guide for **System & App Protection Override** (macOS 27.3+), where there
/// is no prompt, no switch, and the list ignores a dropped app: the user adds
/// the app with **+** and picks how much it may control.
///
/// It always shows the one thing to do now, and moves on by itself:
/// add the app → reopen to check → (only after "Choose Apps") remove it first.
///
/// The little pictures copy Apple's controls because the words aren't enough:
/// macOS highlights **Choose Apps**, which is the wrong answer for an app that
/// needs full control.
struct OverrideGuide: View {
    @ObservedObject var manager: PermissionManager
    let appURL: URL
    let appName: String

    @Environment(\.permissionPilotTint) private var tint

    private var accent: Color { tint ?? .accentColor }
    /// The app reopens itself after a grant; see ``ManualAddHelper``.
    private var reopensItself: Bool { manager.needsFullControl && manager.relaunchAvailable }

    var body: some View {
        VStack(alignment: .leading, spacing: PPDesign.s16) {
            switch manager.fullControlIssue {
            case nil:             add
            case .relaunchNeeded: reopen
            case .chosenAppsOnly: remove
            }
        }
        .padding(PPDesign.s20)
        .frame(width: 420, alignment: .leading)
    }

    // MARK: Stages

    @ViewBuilder
    private var add: some View {
        header(ppFormat("override.add.title", appName), ppLocalized("override.add.subtitle"))
        step(1, ppFormat("override.add.plus", appName), note: ppFormat("override.add.plus.note", appName)) {
            plusMenuPicture
        }
        step(2, ppLocalized(manager.needsFullControl ? "override.add.full" : "override.add.any"),
             note: manager.needsFullControl ? ppFormat("override.add.full.note", appName) : nil) {
            if manager.needsFullControl { choicePicture }
        }
        step(3, ppLocalized("override.add.approve"),
             note: reopensItself ? ppFormat("override.add.approve.note", appName) : nil) { EmptyView() }
        settingsButton
    }

    @ViewBuilder
    private var reopen: some View {
        header(ppLocalized("override.reopen.title"),
               ppFormat(reopensItself ? "override.reopen.auto" : "override.relaunch", appName))
        if manager.relaunchAvailable {
            Button(ppLocalized("override.reopen.now")) { manager.quitAndReopen() }
        }
    }

    @ViewBuilder
    private var remove: some View {
        header(ppLocalized("override.remove.title"), ppFormat("override.remove.subtitle", appName))
        step(nil, ppFormat("override.remove.step", appName), note: ppLocalized("override.remove.note")) {
            minusPicture
        }
        settingsButton
    }

    // MARK: Pieces

    private func header(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: PPDesign.s4) {
            Text(title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func step<Picture: View>(_ number: Int?, _ text: String, note: String?,
                                     @ViewBuilder picture: () -> Picture) -> some View {
        HStack(alignment: .top, spacing: PPDesign.s8) {
            if let number {
                Text("\(number)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 18, height: 18)
                    .background(Circle().fill(Color.primary.opacity(0.08)))
            }
            VStack(alignment: .leading, spacing: PPDesign.s8) {
                Text(text).font(.subheadline)
                picture().accessibilityHidden(true)   // the text says it
                if let note {
                    Text(note).font(.footnote).foregroundStyle(.secondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var settingsButton: some View {
        Button(ppLocalized("action.openSettings")) { manager.openSettings(for: .accessibility) }
            .controlSize(.small)
    }

    // MARK: Pictures of Apple's controls

    private var appIcon: some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: appURL.path))
            .resizable()
            .frame(width: 18, height: 18)
    }

    /// "+" and the menu it opens, with the app under Recently Requested.
    private var plusMenuPicture: some View {
        HStack(spacing: PPDesign.s8) {
            listButtons(marked: "plus")
            Image(systemName: "arrow.right").font(.caption).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 3) {
                Text(ppLocalized("override.mac.recent")).font(.caption2).foregroundStyle(.secondary)
                HStack(spacing: PPDesign.s4) {
                    appIcon
                    Text(appName).font(.caption)
                }
                .marked(accent)
            }
            .padding(PPDesign.s8)
            .panel()
        }
    }

    /// Apple's dialog: the right button is the plain one on the left.
    private var choicePicture: some View {
        HStack(spacing: PPDesign.s8) {
            Text(ppLocalized("override.mac.override"))
                .macButton(fill: Color.primary.opacity(0.14))
                .marked(accent)
            Spacer(minLength: 0)
            Text(ppLocalized("override.mac.chooseApps"))
                .strikethrough()
                .macButton(fill: Color.blue.opacity(0.35))
                .opacity(0.6)
        }
        .padding(PPDesign.s12)
        .panel()
    }

    /// The app's row, selected, and "−".
    private var minusPicture: some View {
        VStack(alignment: .leading, spacing: PPDesign.s8) {
            HStack(spacing: PPDesign.s8) {
                appIcon
                Text(appName).font(.caption)
                Spacer(minLength: 0)
            }
            .padding(PPDesign.s4)
            .background(RoundedRectangle(cornerRadius: 5).fill(Color.blue.opacity(0.45)))
            listButtons(marked: "minus")
        }
        .padding(PPDesign.s8)
        .panel()
    }

    private func listButtons(marked name: String) -> some View {
        HStack(spacing: PPDesign.s4) {
            ForEach(["plus", "minus"], id: \.self) { symbol in
                let image = Image(systemName: symbol).font(.caption.weight(.semibold)).frame(width: 16, height: 16)
                if symbol == name {
                    image.marked(accent)
                } else {
                    image.foregroundStyle(.secondary).padding(3)
                }
            }
        }
    }
}

private extension View {
    /// "Click this one."
    func marked(_ color: Color) -> some View {
        padding(3)
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(color, lineWidth: 2))
    }

    func panel() -> some View {
        background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.06)))
    }

    func macButton(fill: Color) -> some View {
        font(.caption)
            .lineLimit(1)
            .padding(.horizontal, PPDesign.s8)
            .padding(.vertical, PPDesign.s4)
            .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(fill))
    }
}
