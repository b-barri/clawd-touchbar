import Foundation

/// The 8 visual states Clawd can display on the Touch Bar.
/// Raw value is the sprite filename (without extension) under `Resources/sprites/`.
enum ClawdState: String, CaseIterable {
    case waking
    case idle
    case thinking
    case working
    case happy
    case error
    case notification
    case sleeping
}
