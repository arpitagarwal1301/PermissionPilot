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
/// The pictures copy Apple's controls because words aren't enough: macOS
/// highlights **Choose Apps**, the wrong answer for an app that needs full
/// control. They look clickable, so clicking one brings System Settings forward.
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
        .padding(.horizontal, PPDesign.s20)
        .padding(.vertical, PPDesign.s16)
        .frame(width: 420, alignment: .leading)
    }

    // MARK: Stages

    @ViewBuilder
    private var add: some View {
        header(ppFormat("override.add.title", appName), ppLocalized("override.add.subtitle"))
        VStack(spacing: PPDesign.s8) {
            card(1, ppFormat("override.add.plus", appName)) {
                HStack(spacing: PPDesign.s8) {
                    listButtons(marked: "plus")
                    Image(systemName: "arrow.right")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.secondary)
                    appRow.padding(.trailing, PPDesign.s12).macControl(Color.primary.opacity(0.12)).marked(accent)
                }
            }
            card(2, ppLocalized(manager.needsFullControl ? "override.add.full" : "override.add.any")) {
                if manager.needsFullControl {
                    HStack(spacing: PPDesign.s12) {
                        Text(ppLocalized("override.mac.override"))
                            .macButton(Color.primary.opacity(0.2))
                            .marked(accent)
                        Text(ppLocalized("override.mac.chooseApps"))
                            .strikethrough()
                            .foregroundStyle(.secondary)
                            .macButton(Color.blue.opacity(0.22))
                    }
                }
            }
            card(3, ppLocalized("override.add.approve")) { EmptyView() }
            if manager.needsFullControl, !manager.fullControlAssurances.isEmpty { assurances }
        }
        settingsButton
        if reopensItself {
            Text(ppFormat("override.add.note", appName))
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private var reopen: some View {
        HStack(spacing: PPDesign.s12) {
            if reopensItself { ProgressView().controlSize(.small) }
            header(ppLocalized("override.reopen.title"),
                   ppFormat(reopensItself ? "override.reopen.auto" : "override.relaunch", appName))
        }
        if manager.relaunchAvailable {
            Button(ppLocalized("override.reopen.now")) { manager.quitAndReopen() }
                .buttonStyle(HelperButtonStyle(tint: tint))
        }
    }

    @ViewBuilder
    private var remove: some View {
        header(ppLocalized("override.remove.title"), ppFormat("override.remove.subtitle", appName))
        card(nil, ppFormat("override.remove.step", appName)) {
            HStack(spacing: PPDesign.s8) {
                appRow
                    .padding(.trailing, PPDesign.s12)
                    .macControl(Color.blue.opacity(0.45))
                Image(systemName: "arrow.right")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.secondary)
                listButtons(marked: "minus")
            }
        }
        settingsButton
    }

    // MARK: Pieces

    private func header(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.title3.weight(.bold))
                .accessibilityAddTraits(.isHeader)
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func card<Picture: View>(_ number: Int?, _ text: String,
                                     @ViewBuilder picture: () -> Picture) -> some View {
        HStack(alignment: .top, spacing: PPDesign.s12) {
            if let number {
                Text("\(number)")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(HelperButtonStyle.textColor(on: NSColor(accent)))
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(accent))
            }
            VStack(alignment: .leading, spacing: PPDesign.s12) {
                Text(text)
                    .font(.body.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: 22)
                picture()
                    .contentShape(Rectangle())
                    .onTapGesture(perform: openSettings)
                    .accessibilityHidden(true)   // the text says it
            }
            Spacer(minLength: 0)
        }
        .padding(PPDesign.s12)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.06)))
    }

    /// macOS' last dialog lists everything the app could do, in red. True, but it
    /// can't say what the app does do: that's up to the host.
    private var assurances: some View {
        VStack(alignment: .leading, spacing: PPDesign.s8) {
            Label(ppLocalized("override.assure.title"), systemImage: "checkmark.shield.fill")
                .font(.body.weight(.semibold))
                .foregroundStyle(accent)
            Text(ppFormat("override.assure.why", appName))
                .font(.subheadline)
                .foregroundStyle(.secondary)
            ForEach(manager.fullControlAssurances, id: \.self) { fact in
                HStack(alignment: .firstTextBaseline, spacing: PPDesign.s8) {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(accent)
                        .accessibilityHidden(true)
                    Text(fact).font(.subheadline)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(PPDesign.s12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(accent.opacity(0.1)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(accent.opacity(0.35)))
    }

    private var settingsButton: some View {
        Button(action: openSettings) {
            Label(ppLocalized("action.openSettings"), systemImage: "gearshape.fill")
        }
        .buttonStyle(HelperButtonStyle(tint: tint))
    }

    private func openSettings() { manager.openSettings(for: .accessibility) }

    // MARK: Pictures of Apple's controls

    private var appRow: some View {
        HStack(spacing: 6) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: appURL.path))
                .resizable()
                .frame(width: 22, height: 22)
            Text(appName).lineLimit(1)
        }
        .padding(.leading, 6)
        .padding(.vertical, 3)
    }

    /// The list's "+" and "−", one of them the one to click.
    private func listButtons(marked name: String) -> some View {
        HStack(spacing: PPDesign.s4) {
            ForEach(["plus", "minus"], id: \.self) { symbol in
                let image = Image(systemName: symbol).font(.body.weight(.bold)).frame(width: 28, height: 28)
                if symbol == name {
                    image.macControl(Color.primary.opacity(0.2)).marked(accent)
                } else {
                    image.foregroundStyle(.tertiary)
                }
            }
        }
    }
}

private extension View {
    /// "Click this one."
    func marked(_ color: Color) -> some View {
        padding(3)
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(color, lineWidth: 2.5))
            .shadow(color: color.opacity(0.45), radius: 5)
    }

    func macControl(_ fill: Color) -> some View {
        background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(fill))
    }

    func macButton(_ fill: Color) -> some View {
        font(.callout)
            .lineLimit(1)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .macControl(fill)
    }
}
