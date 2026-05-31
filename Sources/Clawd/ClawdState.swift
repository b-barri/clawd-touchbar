import Foundation

/// The 9 visual states Clawd can display on the Touch Bar.
/// Raw value is the sprite filename (without extension) under `Resources/sprites/`.
///
/// `awaiting` (v2) sits between `notification` and `sleeping` so the demo cycle
/// reads as a natural session arc:
/// waking → idle → thinking → working → happy → error → notification → awaiting → sleeping.
enum ClawdState: String, CaseIterable {
    case waking
    case idle
    case thinking
    case working
    case happy
    case error
    case notification
    case awaiting
    case sleeping
}
