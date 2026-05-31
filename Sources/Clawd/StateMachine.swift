import Foundation

/// Maps incoming Claude Code hook events to ClawdState transitions with timing.
///
/// Plan reference: requirements R5-R11. Timing rules are derived from the
/// plan's "Implementation Units" section for U5 plus the U0.1 empirical finding
/// that PostToolUse does NOT fire on tool failure (so we infer failure from
/// "Stop arrived without PostToolUse since the last PreToolUse").
///
/// The state machine is intentionally simple: a switch over (currentState, event)
/// with auto-cancelling transient timers for states that auto-transition (waking
/// → idle after 2s; happy/error → idle/sleeping after 3s).
final class StateMachine {

    /// Auto-transition timings. Configurable so tests can use short intervals.
    struct Timings {
        var wakingToIdle: TimeInterval = 2.0
        var happyToIdle: TimeInterval = 3.0
        var errorToSleeping: TimeInterval = 3.0
        /// v2: how long Clawd waits in `.awaiting` (post-Stop, ready for user)
        /// before falling through to `.sleeping`. Default 30 min — long enough that
        /// "back from coffee" doesn't see the wrong state; short enough that a
        /// machine left overnight doesn't burn cycles on the walking animation.
        var awaitingToSleeping: TimeInterval = 1800.0
        static let production = Timings()
    }

    /// v2: signature widened to carry an optional tool name. PreToolUse threads
    /// `tool_name` through; everything else passes nil. SpriteAnimator uses this
    /// to pick a tool-specific sprite during `.working` while preserving the
    /// existing round-robin pool for unknown tools.
    private let setState: (ClawdState, String?) -> Void
    private let timings: Timings
    private(set) var currentState: ClawdState = .sleeping

    /// "Pending tool" tracking — set on PreToolUse, cleared on PostToolUse.
    /// Stop arriving with this still true implies the turn ended in tool failure.
    private(set) var hasPendingTool: Bool = false

    private var transientTimer: DispatchSourceTimer?

    /// v2.3: tools that block on user input rather than on system work. PreToolUse
    /// for these routes to `.asking` (not `.working`), and skips the pending-tool
    /// flag so that a slow user reply doesn't get misclassified as a tool failure.
    /// AskUserQuestion → Claude asks the user to choose. ExitPlanMode → Claude
    /// asks the user to approve a plan.
    private static let blockingTools: Set<String> = ["AskUserQuestion", "ExitPlanMode"]

    init(timings: Timings = .production, setState: @escaping (ClawdState, String?) -> Void) {
        self.timings = timings
        self.setState = setState
    }

    /// Handle one hook event. Cancels any pending transient transition and
    /// applies the event's state mapping. Idempotent (re-firing the same event
    /// re-triggers any transient timer, which is fine for v1).
    func handle(event: HookEvent) {
        cancelTransient()

        switch event {

        case .sessionStart:
            // R5: SessionStart → waking, settle to idle within 2s.
            transition(to: .waking)
            scheduleTransient(after: timings.wakingToIdle, to: .idle)

        case .userPromptSubmit:
            // R6: UserPromptSubmit (no PreToolUse yet) → thinking.
            // Start of a new turn — clear any stale pending-tool flag.
            hasPendingTool = false
            transition(to: .thinking)

        case .preToolUse(let payload):
            // v2.3: blocking-on-user tools (AskUserQuestion, ExitPlanMode) route to
            // `.asking` so Clawd visibly signals "needs your input" — same semantic
            // as a permission prompt. We deliberately do NOT set hasPendingTool for
            // these: a slow user reply isn't a tool failure.
            if Self.blockingTools.contains(payload.toolName) {
                transition(to: .asking, tool: payload.toolName)
            } else {
                // R7: PreToolUse → working. Mark pending tool for Stop-failure detection.
                // v2: thread tool name through so SpriteAnimator can pick a tool-specific
                // sprite (Bash → typing, Write/Edit → building, Read → idle-reading).
                hasPendingTool = true
                transition(to: .working, tool: payload.toolName)
            }

        case .postToolUse:
            // R8: tool success → happy → idle after 3s.
            // (PostToolUse only fires on success — see U0.1 finding 2.)
            hasPendingTool = false
            transition(to: .happy)
            scheduleTransient(after: timings.happyToIdle, to: .idle)

        case .notification(let payload):
            // v2.3: permission_prompt now routes to `.asking` (unified with blocking
            // tool calls). The `.notification` state stays in the enum for future use
            // (other Anthropic notification types — currently no-op as in v1).
            if payload.notificationType == "permission_prompt" {
                transition(to: .asking)
            }

        case .stop:
            if hasPendingTool {
                // R9 (revised): Stop without preceding PostToolUse → tool failure.
                // Show error briefly, then transition to sleeping.
                hasPendingTool = false
                transition(to: .error)
                scheduleTransient(after: timings.errorToSleeping, to: .sleeping)
            } else {
                // v2: clean Stop → awaiting (Claude finished, your turn). Falls
                // through to sleeping only after a sustained idle window. v1
                // routed straight to sleeping, which read as "session over" at
                // the exact moment the user was supposed to type the next prompt.
                transition(to: .awaiting)
                scheduleTransient(after: timings.awaitingToSleeping, to: .sleeping)
            }

        case .unknown:
            // Forward-compat: unknown event types do not change state.
            break
        }
    }

    private func transition(to newState: ClawdState, tool: String? = nil) {
        currentState = newState
        setState(newState, tool)
    }

    private func scheduleTransient(after seconds: TimeInterval, to state: ClawdState) {
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + seconds)
        timer.setEventHandler { [weak self] in
            guard let self = self else { return }
            self.currentState = state
            self.setState(state, nil)
            self.transientTimer = nil
        }
        timer.resume()
        transientTimer = timer
    }

    private func cancelTransient() {
        transientTimer?.cancel()
        transientTimer = nil
    }
}
