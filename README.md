<p align="center">
  <img src="docs/hero.svg" alt="PermissionPilot — drop-in SwiftUI onboarding + permissions for macOS apps" width="100%">
</p>

# PermissionPilot — macOS permissions & onboarding for SwiftUI

> **PermissionPilot** is a free, MIT-licensed Swift package that checks, requests
> and walks users through macOS permissions — Accessibility, Screen Recording,
> Input Monitoring, Full Disk Access, Camera, Microphone and 11 more — with a
> ready-made SwiftUI onboarding wizard. macOS 12 to 27.3, no dependencies.

<p align="center">
  <a href="https://github.com/arpitagarwal1301/PermissionPilot/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/arpitagarwal1301/PermissionPilot/ci.yml?branch=main&style=flat-square" alt="CI"></a>
  <img src="https://img.shields.io/badge/macOS-12%20to%2027.3-lightgrey.svg?style=flat-square" alt="Supports macOS 12 through macOS 27.3">
  <img src="https://img.shields.io/badge/Swift-5.9+-orange.svg?style=flat-square" alt="Swift 5.9+">
  <img src="https://img.shields.io/badge/SPM-compatible-brightgreen.svg?style=flat-square" alt="SPM compatible">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue.svg?style=flat-square" alt="License: MIT"></a>
</p>

**Drop-in SwiftUI onboarding + permissions flow for non–App Store macOS apps.**
Detects, prompts, deep-links, and onboards across **16 macOS permissions** —
**zero dependencies**, Apple frameworks only. **Works on macOS 12 through the
latest macOS 27.3**, including its new Accessibility rules.

Locally-distributed Mac apps (DMG / Homebrew) can't grant TCC permissions
programmatically — users flip toggles in System Settings, and every app re-invents
detection, prompting, deep-linking, and onboarding UI. PermissionPilot is that
layer, done once:

- 🧭 First-run **wizard** (welcome → permissions → done) with live re-check + auto-advance.
- ✅ Drop-in **rows / checklist / grid** that flip to ✓ and report "N of M enabled."
- 🔗 **Deep-links** to the exact Privacy pane; handles the macOS signing / relaunch / Sequoia gotchas.
- 🆕 **macOS 27.3 ready** — guides users through the new *System & App Protection Override*, and shows **+** instead of drag-and-drop where the lists no longer accept a drop. Older macOS keeps the old steps.
- 🧩 **Composable** — engine only, components only, or the whole flow. No SDK branding: your app's name, icon, and accent.

<p align="center">
  <img src="docs/wizard-flow-light.gif" width="49%" alt="PermissionPilot onboarding — light">
  <img src="docs/wizard-flow-dark.gif" width="49%" alt="PermissionPilot onboarding — dark">
</p>
<p align="center"><sub>The first-run wizard — welcome → grant → done — in light and dark.</sub></p>

## Requirements

- macOS 12+ (tested up to **macOS 27.3**), Swift 5.9+ / Xcode 15+
- Built for **non-sandboxed** apps. The engine + detection work under the App
  Sandbox too, but several permissions (Accessibility, Input Monitoring, Full Disk
  Access, Automation) don't — see **Sandbox compatibility** below.

<details>
<summary><b>Sandbox compatibility</b></summary>

PermissionPilot wraps only public Apple APIs, so its engine and **detection run
fine under the App Sandbox**. Whether a given *permission* is usable while
sandboxed is an Apple/entitlements matter, not a PermissionPilot one — it splits
in three:

- **Usable sandboxed** — add the matching App Sandbox entitlement + usage string:
  Camera, Microphone, Photos, Contacts, Calendars, Reminders, Location, Speech
  Recognition, Bluetooth, Notifications. Screen Recording works too (via
  ScreenCaptureKit), and the System Settings deep-links go through
  `NSWorkspace.open`, which the sandbox permits.
- **Not usable sandboxed** (Apple's position, not a library limit):
  **Accessibility** — `AXIsProcessTrusted()` still returns a value, but
  `AXUIElement` calls fail `.cannotComplete`; **Input Monitoring** — global event
  taps are restricted; **Full Disk Access** — the container blocks file access
  regardless, and the detection heuristic can't read its probe files (reports
  `.unknown`); **Automation** — needs scripting-target entitlements.

> [!WARNING]
> A status call returning a value is **not** proof the capability works. If you're
> sandboxed, verify the real capability under your entitlements — an actual
> `AXUIElement` call, a live `CGEventTap`, a returned capture frame — not just the
> preflight check.

`quitAndReopen()` is sandbox-aware: sandboxed apps can't spawn the detached
shell helper, so there the relaunch goes through LaunchServices
(`NSWorkspace.openApplication`, `createsNewApplicationInstance`) instead —
except for apps marked `LSMultipleInstancesProhibited`, which stay running and
pick up the grant on the next manual restart.

None of this is theoretical: [Wardlume](https://github.com/arpitagarwal1301/wardlume),
a sandboxed menu-bar app, ships its permission flow on PermissionPilot — its
integration testing is what hardened the sandbox-safe relaunch in v0.2.0.
</details>

## Install

Swift Package Manager:

```swift
.package(url: "https://github.com/arpitagarwal1301/PermissionPilot.git", from: "0.3.3")
```

Depend on **`PermissionPilot`** for the full wizard (it re-exports the other two).
For finer-grained use: **`PermissionPilotUI`** (components) or **`PermissionPilotCore`**
(engine, no UI).

## Quick start

```swift
import PermissionPilot

let permissions = PermissionManager(
    required: [.accessibility, .screenRecording],
    optional: [.fullDiskAccess, .camera]
)

var config = OnboardingConfiguration(appName: "YourApp")
config.appIcon = Image("AppIcon")                  // optional; neutral placeholder otherwise
config.reasons = [.accessibility: "So YourApp can resize windows with your hotkey."]

if !PermissionPilot.hasCompletedOnboarding {
    PermissionPilot.presentOnboarding(manager: permissions, configuration: config)
}
```

`presentOnboarding` opens a real, titled `NSWindow` (no faked chrome). Prefer to
embed it? Use `OnboardingView` in your own window/sheet. `PermissionManager` is an
`@MainActor ObservableObject` that auto re-checks when the user returns from
System Settings, so SwiftUI views update on their own.

Tailor the flow via `OnboardingConfiguration`:

```swift
config.showsWelcomeStep = false   // skip the intro (you have your own onboarding)
config.showsDoneStep    = false   // finish straight back to your flow on Continue
config.colorScheme      = .dark   // pin light/dark; nil (default) follows the system
config.tint             = .indigo // accent; icon and per-permission reasons too
```

> [!TIP]
> Already have your own onboarding and just want the live permission UI? Skip the
> wizard entirely and drop `PermissionsView(manager:)` / `PermissionChecklist(manager:)`
> straight into your views.

## macOS 27.3 permissions changes

macOS 27.3 changed two things that break first-run permission flows:

- **Accessibility** — ordinary apps moved out of the Accessibility list into a
  *System & App Protection Override* list with no prompt, no switch and no
  drag-and-drop. Apps that need full control of the Mac see a long red warning
  first.
- **Screen Recording, Input Monitoring, Full Disk Access** — their lists no
  longer accept a dragged app, so the helper shows **+** instead.

PermissionPilot 0.3.3 handles both by itself; earlier macOS versions keep the old
steps.

<details>
<summary><b>For apps that need full control of the Mac</b></summary>

With an event tap, or if you post events to any app, pass `needsFullControl`.
Since macOS 27.3 the user can allow Accessibility for a few chosen apps only,
which makes `AXIsProcessTrusted()` true while your tap receives nothing.

macOS also shows a long red warning first. The helper tells the user about it
before it appears, then shows what *your* app does next to each line. All the
text about your app comes from you, so say only what's true; anything you leave
out reads "Not used".

```swift
let permissions = PermissionManager(
    required: [.accessibility],
    needsFullControl: true,
    fullControlExplanation: FullControlExplanation(
        purpose: "YourApp uses it only to move your windows.",
        control: "Only to move windows",
        facts: ["Never records what you type"]
    )
)

// Your own Enable button (the wizard and checklist do this already):
ManualAddHelper.request(.accessibility, manager: permissions)

// The app reopens itself to confirm the grant. At launch, let setup finish:
if OnboardingState.isUnderWay {
    PermissionPilot.presentOnboarding(manager: permissions, configuration: config)
}
```
</details>

<details>
<summary><b>Components &amp; engine only</b></summary>

```swift
// Components — drop into your own onboarding UI:
PermissionChecklist(manager: permissions)                       // card + counter + live rows
PermissionsView(manager: permissions)                           // adds a List ⇄ Grid toggle
JustInTimePermissionButton(manager: permissions, permission: .camera)

// Engine — no UI:
permissions.refresh()                                           // re-detect now
permissions.request(.screenRecording)                           // prompt or deep-link
permissions.status(for: .screenRecording)                       // .granted / .denied / …
permissions.allRequiredGranted
```

Theme with `OnboardingConfiguration(appName:tint:)` or `.permissionPilotTint(_:)`
on any subtree. Colors are system-semantic (adapt to dark mode / contrast /
accent); green means granted only, and status is never conveyed by color alone
(VoiceOver reads it out).
</details>

## ⚠️ The two things that will bite you

**1 — Info.plist usage strings.** A prompt-based permission **crashes the app on
first request** without its usage-description key (PermissionPilot asserts and
fails gracefully instead of crashing, but the permission won't work until you add
it). Add the keys you use: `NSCameraUsageDescription`, `NSMicrophoneUsageDescription`,
`NSContactsUsageDescription`, `NSPhotoLibraryUsageDescription`,
`NSLocationWhenInUseUsageDescription`, `NSSpeechRecognitionUsageDescription`,
`NSBluetoothAlwaysUsageDescription`. **Calendars/Reminders need both** the macOS
14+ `…FullAccessUsageDescription` and the 12–13 legacy key. (Notifications,
Accessibility, Screen Recording, Input Monitoring need none.)

**2 — Code-signing & TCC persistence.** macOS ties every grant to your **code
signature + bundle ID**. Ad-hoc / unsigned / changing signatures look like a "new
app" on each rebuild and **drop all grants**. Sign with a **stable identity**
(Apple Development in dev; **Developer ID + notarization** for distribution) and
keep the bundle ID constant. Recover a stuck state with
`tccutil reset <Service> <bundle-id>`. On **MDM-managed Macs**, corporate PPPC
policy can silently suppress prompts for non-notarized apps. PermissionPilot
surfaces these states clearly but **cannot fix signing** — that's your build setup.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/board-grid-dark.png">
    <img src="docs/board-grid-light.png" width="600" alt="All 16 macOS permissions in the List ⇄ Grid board">
  </picture>
</p>
<p align="center"><sub>All 16 permissions — List ⇄ Grid, live status. Adapts to your theme.</sub></p>

<details>
<summary><b>Per-permission reference</b> — detection · prompt · Settings anchor · Info.plist key</summary>

| Permission | Detection | In-app prompt? | Settings anchor | Info.plist key |
|---|---|---|---|---|
| Accessibility | `AXIsProcessTrusted` | system prompt → Settings | `Privacy_Accessibility` | — |
| Screen Recording | `CGPreflightScreenCaptureAccess` | `CGRequestScreenCaptureAccess` | `Privacy_ScreenCapture` | — |
| Input Monitoring | `IOHIDCheckAccess(.listenEvent)` | `IOHIDRequestAccess` | `Privacy_ListenEvent` | — |
| Camera | `AVCaptureDevice.authorizationStatus(.video)` | `requestAccess(.video)` | `Privacy_Camera` | **`NSCameraUsageDescription`** |
| Microphone | `AVCaptureDevice.authorizationStatus(.audio)` | `requestAccess(.audio)` | `Privacy_Microphone` | **`NSMicrophoneUsageDescription`** |
| Location | `CLLocationManager.authorizationStatus` | `requestWhenInUseAuthorization` | `Privacy_LocationServices` | **`NSLocationWhenInUseUsageDescription`** |
| Contacts | `CNContactStore.authorizationStatus(.contacts)` | `requestAccess(.contacts)` | `Privacy_Contacts` | **`NSContactsUsageDescription`** |
| Calendars | `EKEventStore.authorizationStatus(.event)` | `requestFullAccessToEvents`¹ | `Privacy_Calendars` | **`NSCalendarsFullAccessUsageDescription`**¹ |
| Reminders | `EKEventStore.authorizationStatus(.reminder)` | `requestFullAccessToReminders`¹ | `Privacy_Reminders` | **`NSRemindersFullAccessUsageDescription`**¹ |
| Photos | `PHPhotoLibrary.authorizationStatus(.readWrite)` | `requestAuthorization(.readWrite)` | `Privacy_Photos` | **`NSPhotoLibraryUsageDescription`** |
| Speech Recognition | `SFSpeechRecognizer.authorizationStatus` | `requestAuthorization` | `Privacy_SpeechRecognition` | **`NSSpeechRecognitionUsageDescription`** |
| Bluetooth | `CBManager.authorization` | instantiate `CBCentralManager` | `Privacy_Bluetooth` | **`NSBluetoothAlwaysUsageDescription`** |
| Notifications | `getNotificationSettings` (async) | `requestAuthorization` | — | — |
| Full Disk Access | heuristic read of a TCC-protected path | none — deep-link only | `Privacy_AllFiles` | — |
| Automation | none — per-target Apple Events | none — deep-link only | `Privacy_Automation` | — |
| Local Network | none — no status API (macOS 15+) | none — deep-link only | `Privacy_LocalNetwork` | — |

¹ macOS 14+ uses `requestFullAccessTo…` + the `…FullAccessUsageDescription` keys;
12–13 use `requestAccess(to:)` + legacy `NSCalendarsUsageDescription` /
`NSRemindersUsageDescription`. PermissionPilot picks the right API/key per OS.

Notes: **Notifications** status is async-only (served from a cache, auto-refreshed).
**Input Monitoring** and pre-Sequoia **Screen Recording** only apply after a quit &
reopen — the wizard surfaces a **Quit & Reopen** button (`manager.quitAndReopen()`).
**Automation / Local Network / Full Disk Access** are deep-link-only (no honest
in-app prompt), so their rows always open System Settings.
</details>

## Common questions

**How do I check Accessibility permission in Swift?**
`AXIsProcessTrusted()` is the raw call. With PermissionPilot:
`permissions.status(for: .accessibility)` returns `.granted` / `.denied` and a
`PermissionManager` re-checks on its own when the user comes back from System
Settings. On macOS 27.3 that call can be true while your event tap receives
nothing — see the full-control note above.

**How do I request Screen Recording permission?**
Underneath it's `CGPreflightScreenCaptureAccess()` and
`CGRequestScreenCaptureAccess()`. Call `permissions.request(.screenRecording)`
and PermissionPilot prompts or opens the right System Settings pane. Before
macOS 15 the grant only applies after a quit and reopen; the wizard shows a
**Quit & Reopen** button for that.

**How do I detect Full Disk Access?**
macOS has no public API for it. PermissionPilot uses the TCC-protected-file probe
(see credits) and, because the answer is a heuristic, links straight to
`Privacy_AllFiles` instead of pretending to prompt.

**How do I open System Settings on the right Privacy pane?**
`permissions.openSettings(for: .inputMonitoring)` — the anchor for every
permission is in the **Per-permission reference** table above.

**Why do my permissions reset every time I rebuild?**
Your signing identity changed. TCC ties each grant to code signature plus bundle
ID; see **The two things that will bite you** above.

**What changed in macOS 27.3?**
Ordinary apps moved out of the Accessibility list into a *System & App Protection
Override* list with no prompt, no switch and no drag and drop, and Screen
Recording, Input Monitoring and Full Disk Access lists no longer take a dropped
app. PermissionPilot 0.3.2 and 0.3.3 guide the user through both; earlier macOS
versions keep the old steps. Details in [macOS 27.3 permissions changes](#macos-273-permissions-changes)
and the [changelog](CHANGELOG.md).

**Does it work in sandboxed or Mac App Store apps?**
The engine and detection do; some permissions are Apple-restricted when
sandboxed. See **Sandbox compatibility** above.

## Try the demo

The full wizard plus a live status window showing all 16 permissions (List ⇄
Grid) — no build required, good for evaluating the flow before you integrate.
Both downloads are universal (Apple Silicon + Intel). Neither is notarized (this
repo ships no paid Developer ID), so each needs a **one-time, GUI-only** approval.

**Recommended — the installer (`.pkg`):**
1. Download **[PermissionPilot-Demo.pkg](https://github.com/arpitagarwal1301/PermissionPilot/releases/latest/download/PermissionPilot-Demo.pkg)** from the latest release.
2. Open it. If macOS calls it "unidentified," **right-click the `.pkg` → Open** (or System Settings → Privacy & Security → **Open Anyway**) — once.
3. Click through the installer. `PermissionPilot Demo` lands in Applications and **opens normally afterward** — pkg-installed files aren't quarantined, so there's no per-launch prompt.

**Alternative — the disk image (`.dmg`):**
1. Download **[PermissionPilot-Demo.dmg](https://github.com/arpitagarwal1301/PermissionPilot/releases/latest/download/PermissionPilot-Demo.dmg)**, open it, and drag **PermissionPilot Demo** into Applications.
2. macOS blocks it on first launch — unsigned downloads are just quarantined. Clear it once: **right-click the app → Open → Open**, or in Terminal:
   ```bash
   xattr -dr com.apple.quarantine "/Applications/PermissionPilot Demo.app"
   ```

> [!NOTE]
> For your *own* app, sign with a stable identity (Developer ID + notarization for
> distribution) — see the code-signing note above. The demo is ad-hoc signed only
> because this repo ships no paid Developer ID.

### Build it yourself

```bash
Example/build-demo-app.sh --open
```

Builds, signs (with your local identity), and launches the demo as its own `.app`.
**Don't** test permissions with `swift run PermissionPilotDemo`: an unbundled,
unsigned binary is attributed to the **responsible parent process** (your
terminal), so System Settings shows the wrong app and toggles never stick.

## In the wild

<p align="center"><sub><b>IN THE WILD</b> — real apps shipping on PermissionPilot are the whole reward:</sub></p>
<p align="center">
  <a href="https://github.com/arpitagarwal1301/wardlume"><img src="docs/wardlume-icon.png" width="48" alt="Wardlume app icon"></a>
  <br>
  <a href="https://github.com/arpitagarwal1301/wardlume"><b>Wardlume</b></a>
  <br>
  <sub>Lock your Mac so people can watch your AI agents work — but can't touch it.<br>
  Sandboxed menu-bar app · its entire permission flow runs on PermissionPilot · <a href="https://github.com/arpitagarwal1301/PermissionPilot/pulls">add your app →</a></sub>
</p>

## License & credits

[MIT](LICENSE). No third-party code — detection, deep-links, the wizard, and
drag-to-authorize are original. The Full Disk Access check uses the
TCC-protected-file probe technique, as also used by the MIT-licensed
[FullDiskAccess](https://github.com/inket/FullDiskAccess).

---

<p align="center"><sub>Built by <a href="https://github.com/arpitagarwal1301">Arpit Agarwal</a> · zero dependencies, Apple frameworks only.</sub></p>
