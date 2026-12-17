import Foundation

/// What your app really does with full control of the Mac (macOS 27.3+).
///
/// Before it allows **Override System Protections**, macOS shows a red warning
/// that lists everything *any* app could do with it, under four headings. The
/// helper puts your answer next to each of them. Say only what's true.
///
/// ```swift
/// FullControlExplanation(
///     purpose: "Acme uses it only to move your windows.",
///     control: "Only to move windows",
///     facts: ["Never records what you type"]
/// )
/// ```
public struct FullControlExplanation: Equatable, Sendable {
    /// One sentence on why the app needs it, shown before the warning appears.
    public var purpose: String?
    /// "View Hidden and Recently Deleted Photos". `nil` shows "Not used".
    public var photos: String?
    /// "View History and Browse as You on Websites". `nil` shows "Not used".
    public var browsing: String?
    /// "Control Your Mac, Apps and Settings". `nil` shows "Not used".
    public var control: String?
    /// "Read and Monitor Everything". `nil` shows "Not used".
    public var monitoring: String?
    /// Short facts shown before the warning appears, two or three at most.
    public var facts: [String]

    public init(
        purpose: String? = nil,
        photos: String? = nil,
        browsing: String? = nil,
        control: String? = nil,
        monitoring: String? = nil,
        facts: [String] = []
    ) {
        self.purpose = purpose
        self.photos = photos
        self.browsing = browsing
        self.control = control
        self.monitoring = monitoring
        self.facts = facts
    }
}
