import Foundation

/// Where the user is in allowing an app under System & App Protection Override.
enum OverrideStep: Int {
    /// Before System Settings opens: what's about to happen.
    case intro
    /// Click + and pick the app.
    case add
    /// Override System Protections or Choose Apps.
    case choose
    /// The red warning, then the password.
    case approve
    /// In the Choose Apps list, which isn't enough. Nothing is allowed yet.
    case wrongList

    /// The step that System Settings' open sheets belong to; `nil` if they don't
    /// tell. Window sizes are public, their titles would need Screen Recording.
    /// Measured on 27.3 (26C62): the choice is 540×338, the red warning 540×795,
    /// the Choose Apps list 460×343. The password (260×321) comes on top of any
    /// of them, so it says nothing. If Apple changes them, Back and Next still work.
    static func showing(sheets: [CGSize]) -> OverrideStep? {
        if sheets.isEmpty { return .add }
        for sheet in sheets {
            if (500...600).contains(sheet.width) { return sheet.height < 500 ? .choose : .approve }
            if (400..<500).contains(sheet.width) { return .wrongList }
        }
        return nil
    }
}

/// Turns what's on screen into steps: moves only when that changes, so it never
/// fights the Back and Next buttons, and not on a sheet that's still animating.
struct OverrideStepTracker {
    private var settled: OverrideStep? = .add
    private var candidate: OverrideStep?
    private var ticks = 0

    /// The step to move to, if the sheets just settled on another one.
    mutating func update(_ seen: OverrideStep?) -> OverrideStep? {
        guard let seen, seen != settled else { candidate = nil; return nil }
        if seen != candidate { candidate = seen; ticks = 0 }
        ticks += 1
        // Between two sheets there's a moment with none: going back waits longer.
        guard ticks >= (seen == .add ? 6 : 2) else { return nil }
        settled = seen
        candidate = nil
        return seen
    }
}
