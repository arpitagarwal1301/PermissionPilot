import SwiftUI
import AppKit
import PermissionPilotCore

/// The guide for **System & App Protection Override** (macOS 27.3+), where there
/// is no prompt, no switch, and the list ignores a dropped app: the user adds
/// the app with **+**, picks how much it may control, and gets past a long red
/// warning.
///
/// It shows only the one thing to do now. ``ManualAddHelper`` moves it along
/// with System Settings; Back and Next are there in case it can't tell.
///
/// The pictures copy Apple's controls because words aren't enough: macOS
/// highlights **Choose Apps**, the wrong answer for an app that needs full
/// control. Only our own buttons are filled with the host's tint.
struct OverrideGuide: View {
    @ObservedObject var manager: PermissionManager
    let appURL: URL
    let appName: String
    @Binding var step: OverrideStep
    /// System Settings isn't open (any more): offer to open it.
    var settingsMissing = false
    /// Show Back and Next: nothing moves this along, or it hasn't for a while.
    var offersNavigation = true
    /// The user read the intro and wants to go on.
    var onStart: () -> Void = {}

    @Environment(\.permissionPilotTint) private var tint

    private var accent: Color { tint ?? .accentColor }
    private var explanation: FullControlExplanation? { manager.fullControlExplanation }
    /// The app reopens itself after a grant; see ``ManualAddHelper``.
    private var reopensItself: Bool { manager.needsFullControl && manager.relaunchAvailable }

    var body: some View {
        VStack(alignment: .leading, spacing: PPDesign.s16) {
            switch manager.fullControlIssue {
            case .relaunchNeeded: reopen
            case .chosenAppsOnly: remove
            case nil:
                switch step {
                case .intro:     intro
                case .wrongList: wrongList
                case .add, .choose, .approve:
                    progress
                    if step == .add { add } else if step == .choose { choose } else { approve }
                    navigation
                }
            }
        }
        .padding(.horizontal, PPDesign.s20)
        .padding(.vertical, PPDesign.s16)
        .frame(width: 420, alignment: .leading)
    }

    // MARK: Before System Settings opens

    @ViewBuilder
    private var intro: some View {
        VStack(spacing: PPDesign.s12) {
            appIcon(48)
            Text(ppLocalized("override.intro.title"))
                .font(.title2.weight(.bold))
                .accessibilityAddTraits(.isHeader)
            warningPicture
            VStack(spacing: PPDesign.s4) {
                Text(ppLocalized("override.intro.why")).foregroundStyle(.secondary)
                if let purpose = explanation?.purpose { Text(purpose).fontWeight(.medium) }
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity)
        VStack(alignment: .leading, spacing: PPDesign.s8) {
            ForEach(explanation?.facts ?? [], id: \.self) { fact($0, "checkmark.circle.fill") }
            fact(ppLocalized("override.intro.undo"), "arrow.uturn.backward.circle.fill")
        }
        Button(ppLocalized("override.intro.start"), action: onStart)
            .buttonStyle(HelperButtonStyle(tint: tint))
    }

    private func fact(_ text: String, _ symbol: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: PPDesign.s8) {
            Image(systemName: symbol).foregroundStyle(accent).accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// macOS' warning in miniature, so it's familiar when it comes.
    private var warningPicture: some View {
        func line(_ width: CGFloat) -> some View {
            Capsule().fill(Color.primary.opacity(0.25)).frame(width: width, height: 5)
        }
        return VStack(spacing: 7) {
            Image(systemName: "exclamationmark.octagon.fill")
                .font(.system(size: 30))
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, .red)
            line(110)
            line(76)
            ForEach(0..<3, id: \.self) { _ in
                HStack(spacing: PPDesign.s8) {
                    line(112)
                    Text(verbatim: "OK")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.red)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                        .macControl(Color.primary.opacity(0.12))
                }
            }
        }
        .padding(PPDesign.s12)
        .frame(width: 190)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.05)))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Color.primary.opacity(0.2)))
        .frame(maxWidth: .infinity)
        .padding(.vertical, PPDesign.s12)
        .sceneBackground()
        .accessibilityHidden(true)
    }

    // MARK: In System Settings

    private var progress: some View {
        HStack(spacing: 5) {
            ForEach(1...3, id: \.self) { number in
                Capsule()
                    .fill(number <= step.rawValue ? accent : Color.primary.opacity(0.15))
                    .frame(width: 26, height: 4)
            }
            Spacer()
            Text(String(format: ppLocalized("override.step"), step.rawValue, 3))
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var add: some View {
        title(ppFormat("override.add.title", appName))
        scene {
            VStack(alignment: .leading, spacing: PPDesign.s12) {
                placeholderRow(150)
                click(1, "override.add.plus") { ListButtons(marked: "plus", accent: accent) }
                Divider()
                click(2, "override.add.pick") { appRow.macControl(Color.primary.opacity(0.14)).marked(accent) }
            }
        }
    }

    @ViewBuilder
    private var choose: some View {
        let full = manager.needsFullControl
        title(ppLocalized(full ? "override.choose.title" : "override.choose.anyTitle"))
        scene {
            HStack(alignment: .top, spacing: 0) {
                VStack(spacing: PPDesign.s12) {
                    Text(ppLocalized("override.mac.override"))
                        .macButton(Color.primary.opacity(0.2))
                        .marked(full ? accent : .clear)
                    if full { verdict("override.choose.can", "checkmark.circle.fill").foregroundStyle(accent) }
                }
                Spacer(minLength: PPDesign.s8)
                VStack(spacing: PPDesign.s12) {
                    Text(ppLocalized("override.mac.chooseApps"))
                        .foregroundStyle(full ? .secondary : .primary)
                        .macButton(Color.blue.opacity(full ? 0.22 : 0.5))
                        .padding(3)
                    if full { verdict("override.choose.cannot", "xmark.circle").foregroundStyle(.secondary) }
                }
            }
        }
        detail(full ? ppFormat("override.choose.why", appName) : ppLocalized("override.choose.any"))
    }

    private func verdict(_ key: String, _ symbol: String) -> some View {
        Label(ppLocalized(key), systemImage: symbol).font(.subheadline.weight(.medium))
    }

    @ViewBuilder
    private var approve: some View {
        VStack(alignment: .leading, spacing: PPDesign.s4) {
            title(ppLocalized("override.approve.title"))
            detail(explanation == nil ? ppLocalized("override.approve.plain")
                                      : ppFormat("override.approve.why", appName))
        }
        if let explanation {
            // In the order of Apple's list, to be read side by side.
            VStack(spacing: 0) {
                answer("photo", "override.approve.photos", explanation.photos)
                Divider()
                answer("globe", "override.approve.browsing", explanation.browsing)
                Divider()
                answer("display", "override.approve.control", explanation.control)
                Divider()
                answer("eye", "override.approve.monitoring", explanation.monitoring)
            }
            .sceneBackground()
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        VStack(alignment: .leading, spacing: PPDesign.s8) {
            Text(ppLocalized("override.approve.turn"))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(accent)
            HStack(spacing: PPDesign.s8) {
                Text(ppLocalized("override.mac.everyOK")).foregroundStyle(.red).macButton(Color.primary.opacity(0.14))
                arrow
                Text(ppLocalized("override.mac.allow")).macButton(Color.primary.opacity(0.14))
                arrow
                Label(ppLocalized("override.mac.password"), systemImage: "lock.fill").macButton(Color.primary.opacity(0.14))
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// One line of Apple's warning, answered: highlighted if the app does use it.
    private func answer(_ symbol: String, _ key: String, _ use: String?) -> some View {
        HStack(spacing: PPDesign.s12) {
            Image(systemName: symbol)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(use == nil ? Color.secondary : HelperButtonStyle.textColor(on: NSColor(accent)))
                .frame(width: 32, height: 32)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(use == nil ? Color.primary.opacity(0.1) : accent))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(ppLocalized(key)).font(.subheadline).foregroundStyle(.secondary)
                Text(use ?? ppLocalized("override.approve.notUsed"))
                    .fontWeight(.semibold)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, PPDesign.s12)
        .padding(.vertical, 9)
        .background(use == nil ? Color.clear : accent.opacity(0.14))
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var navigation: some View {
        if offersNavigation || settingsMissing {
            HStack {
                if offersNavigation, step != .add { stepButton("override.back", by: -1) }
                Spacer()
                if settingsMissing { settingsButton }
                if offersNavigation, step != .approve { stepButton("override.next", by: 1) }
            }
        } else {
            Text(ppLocalized("override.auto"))
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private func stepButton(_ key: String, by offset: Int) -> some View {
        Button(ppLocalized(key)) { step = OverrideStep(rawValue: step.rawValue + offset) ?? step }
            .buttonStyle(HelperButtonStyle(tint: tint, isPrimary: false))
    }

    private var settingsButton: some View {
        Button(ppLocalized("action.openSettings"), action: openSettings)
            .buttonStyle(HelperButtonStyle(tint: tint, isPrimary: false))
    }

    // MARK: Afterwards

    @ViewBuilder
    private var reopen: some View {
        HStack(spacing: PPDesign.s12) {
            if reopensItself { ProgressView().controlSize(.small) }
            VStack(alignment: .leading, spacing: PPDesign.s4) {
                title(ppLocalized("override.reopen.title"))
                detail(ppFormat(reopensItself ? "override.reopen.auto" : "override.relaunch", appName))
            }
        }
        if manager.relaunchAvailable {
            Button(ppLocalized("override.reopen.now")) { manager.quitAndReopen() }
                .buttonStyle(HelperButtonStyle(tint: tint))
        }
    }

    /// Choose Apps was allowed: there's no way to change it but to start over.
    @ViewBuilder
    private var remove: some View {
        VStack(alignment: .leading, spacing: PPDesign.s4) {
            title(ppFormat("override.remove.title", appName))
            detail(ppLocalized("override.remove.why"))
        }
        scene {
            VStack(alignment: .leading, spacing: PPDesign.s12) {
                click(1, "override.remove.select") { appRow.macControl(Color.blue.opacity(0.5)).marked(accent) }
                Divider()
                click(2, "override.remove.minus") { ListButtons(marked: "minus", accent: accent) }
                Divider()
                click(3, "override.remove.password") {
                    Image(systemName: "lock.fill").frame(width: 32, height: 32)
                        .macControl(Color.primary.opacity(0.14))
                        .padding(3)
                }
            }
        }
        detail(ppLocalized("override.remove.next"))
        if settingsMissing { settingsButton }
    }

    /// Caught in time: the Choose Apps list is open, but nothing is allowed yet.
    @ViewBuilder
    private var wrongList: some View {
        VStack(alignment: .leading, spacing: PPDesign.s4) {
            title(ppLocalized("override.wrong.title"))
            detail(ppFormat("override.wrong.why", appName))
        }
        scene {
            click(nil, "override.wrong.done") {
                Text(ppLocalized("override.mac.done")).foregroundStyle(.white).macButton(.blue).marked(accent)
            }
        }
        detail(ppLocalized("override.wrong.next"))
    }

    // MARK: Pieces

    private func title(_ text: String) -> some View {
        Text(text)
            .font(.title3.weight(.bold))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    private func detail(_ text: String) -> some View {
        Text(text)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// One click, in order: number, what to do, and a picture of the control.
    private func click<Control: View>(_ number: Int?, _ key: String,
                                      @ViewBuilder _ control: () -> Control) -> some View {
        HStack(spacing: PPDesign.s12) {
            if let number {
                Text(verbatim: "\(number)")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(HelperButtonStyle.textColor(on: NSColor(accent)))
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(accent))
            }
            Text(ppLocalized(key)).fontWeight(.medium).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: PPDesign.s8)
            control()
        }
    }

    private func placeholderRow(_ width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Capsule().fill(Color.primary.opacity(0.18)).frame(width: width, height: 7)
            Divider()
        }
    }

    /// The app as the list and the menu show it.
    private var appRow: some View {
        HStack(spacing: 6) {
            appIcon(22)
            Text(appName).lineLimit(1).truncationMode(.middle)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .frame(maxWidth: 190)
        .fixedSize(horizontal: true, vertical: false)
    }

    private var arrow: some View {
        Image(systemName: "arrow.right")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
    }

    private func appIcon(_ size: CGFloat) -> some View {
        Image(nsImage: NSWorkspace.shared.icon(forFile: appURL.path))
            .resizable()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }

    /// Apple's controls, on a panel of their own. They look clickable, so a click
    /// brings System Settings forward.
    private func scene<Picture: View>(@ViewBuilder _ picture: () -> Picture) -> some View {
        picture()
            .padding(PPDesign.s12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .sceneBackground()
            .contentShape(Rectangle())
            .onTapGesture(perform: openSettings)
            .accessibilityElement(children: .combine)
    }

    private func openSettings() { manager.openSettings(for: .accessibility) }
}

/// A privacy list's "+" and "−", one of them the one to click.
struct ListButtons: View {
    let marked: String
    let accent: Color

    var body: some View {
        HStack(spacing: PPDesign.s8) {
            ForEach(["plus", "minus"], id: \.self) { symbol in
                let image = Image(systemName: symbol).font(.title3.weight(.bold)).frame(width: 32, height: 32)
                if symbol == marked {
                    image.macControl(Color.primary.opacity(0.2)).marked(accent)
                } else {
                    image.foregroundStyle(.tertiary)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

private extension View {
    /// "Click this one."
    func marked(_ color: Color) -> some View {
        padding(3)
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(color, lineWidth: 2.5))
    }

    func sceneBackground() -> some View {
        background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.06)))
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
