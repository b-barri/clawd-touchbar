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
        static let production = Timings()
    }

    private let setState: (ClawdState) -> Void
    private let timings: Timings
    private(set) var currentState: ClawdState = .sleeping

    /// "Pending tool" tracking — set on PreToolUse, cleared on PostToolUse.
    /// Stop arriving with this still true implies the turn ended in tool failure.
    private(set) var hasPendingTool: Bool = false

    private var transientTimer: DispatchSourceTimer?

    init(timings: Timings = .production, setState: @escaping (ClawdState) -> Void) {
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

        case .preToolUse:
            // R7: PreToolUse → working. Mark pending tool for Stop-failure detection.
            hasPendingTool = true
            transition(to: .working)

        case .postToolUse:
            // R8: tool success → happy → idle after 3s.
            // (PostToolUse only fires on success — see U0.1 finding 2.)
            hasPendingTool = false
            transition(to: .happy)
            scheduleTransient(after: timings.happyToIdle, to: .idle)

        case .notification(let payload):
            // R10: Notification(permission_prompt) → notification, persists until next event.
            // Other notification types are no-ops in v1.
            if payload.notificationType == "permission_prompt" {
                transition(to: .notification)
            }

        case .stop:
            if hasPendingTool {
                // R9 (revised): Stop without preceding PostToolUse → tool failure.
                // Show error briefly, then transition to sleeping.
                hasPendingTool = false
                transition(to: .error)
                scheduleTransient(after: timings.errorToSleeping, to: .sleeping)
            } else {
                // R11: clean Stop → sleeping.
                transition(to: .sleeping)
            }

        case .unknown:
            // Forward-compat: unknown event types do not change state.
            break
        }
    }

    private func transition(to newState: ClawdState) {
        currentState = newState
        setState(newState)
    }

    private func scheduleTransient(after seconds: TimeInterval, to state: ClawdState) {
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + seconds)
        timer.setEventHandler { [weak self] in
            guard let self = self else { return }
            self.currentState = state
            self.setState(state)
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
