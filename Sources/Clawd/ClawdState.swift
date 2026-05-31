import Foundation

/// The 10 visual states Clawd can display on the Touch Bar.
/// Raw value is the sprite filename (without extension) under `Resources/sprites/`.
///
/// State ordering mirrors a typical session arc for the demo cycle:
/// waking → idle → thinking → working → happy → error → notification → asking → awaiting → sleeping.
///
/// `asking` (v2.3) fires for blocking-on-user signals: permission prompts AND
/// blocking tool calls (AskUserQuestion, ExitPlanMode). Distinct from `notification`
/// which is reserved for non-blocking notification types.
enum ClawdState: String, CaseIterable {
    case waking
    case idle
    case thinking
    case working
    case happy
    case error
    case notification
    case asking
    case awaiting
    case sleeping
}
