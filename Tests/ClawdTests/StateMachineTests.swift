#if canImport(XCTest)
import XCTest
@testable import Clawd

/// Tests for StateMachine — covers brainstorm AE1–AE6 plus a few edge cases.
/// Uses short timings (0.05s) so tests don't wait the real 2-3 second auto-transitions.
final class StateMachineTests: XCTestCase {

    private var transitions: [ClawdState] = []
    private var sm: StateMachine!

    private let fastTimings = StateMachine.Timings(
        wakingToIdle: 0.05,
        happyToIdle: 0.05,
        errorToSleeping: 0.05
    )

    override func setUp() {
        super.setUp()
        transitions = []
        sm = StateMachine(timings: fastTimings) { [weak self] state in
            self?.transitions.append(state)
        }
    }

    // MARK: - Happy-path transitions

    /// AE1: sleeping + SessionStart → waking → (after 2s) idle
    func testSessionStart_transitionsToWaking_thenAutoIdle() {
        sm.handle(event: .sessionStart(.init(sessionId: "x", source: "startup", model: nil)))
        XCTAssertEqual(transitions, [.waking])
        XCTAssertEqual(sm.currentState, .waking)

        let exp = expectation(description: "auto idle")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            XCTAssertEqual(self.transitions, [.waking, .idle])
            XCTAssertEqual(self.sm.currentState, .idle)
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)
    }

    /// AE2: UserPromptSubmit → thinking; subsequent PreToolUse → working
    func testPromptSubmit_thenPreToolUse_transitionsThinkingToWorking() {
        sm.handle(event: .userPromptSubmit(.init(sessionId: "x", prompt: "do it")))
        sm.handle(event: .preToolUse(.init(sessionId: "x", toolName: "Bash", toolUseId: "t1")))
        XCTAssertEqual(transitions, [.thinking, .working])
        XCTAssertTrue(sm.hasPendingTool)
    }

    /// AE3: PostToolUse → happy → (after 3s) idle. Pending-tool cleared.
    func testPostToolUse_transitionsToHappy_thenAutoIdle_clearsPending() {
        sm.handle(event: .preToolUse(.init(sessionId: "x", toolName: "Bash", toolUseId: "t1")))
        sm.handle(event: .postToolUse(.init(sessionId: "x", toolName: "Bash", toolUseId: "t1", durationMs: 42)))
        XCTAssertEqual(transitions, [.working, .happy])
        XCTAssertFalse(sm.hasPendingTool)

        let exp = expectation(description: "auto idle")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            XCTAssertEqual(self.transitions, [.working, .happy, .idle])
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)
    }

    /// AE5: Notification(permission_prompt) → notification, persists until next event
    func testNotificationPermissionPrompt_transitionsToNotification_andPersists() {
        sm.handle(event: .notification(.init(sessionId: "x", notificationType: "permission_prompt", message: nil)))
        XCTAssertEqual(transitions, [.notification])

        // No auto-transition — let timer window pass and confirm state hasn't moved.
        let exp = expectation(description: "no auto transition")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            XCTAssertEqual(self.transitions, [.notification])
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)
    }

    /// Notifications other than permission_prompt are no-ops in v1.
    func testNotification_otherType_isNoOp() {
        sm.handle(event: .notification(.init(sessionId: "x", notificationType: "some_other_type", message: nil)))
        XCTAssertEqual(transitions, [])
    }

    /// AE6: clean Stop (no pending tool) → sleeping
    func testStop_withoutPendingTool_transitionsToSleeping() {
        sm.handle(event: .stop(.init(sessionId: "x", stopHookActive: false)))
        XCTAssertEqual(transitions, [.sleeping])
        XCTAssertEqual(sm.currentState, .sleeping)
    }

    // MARK: - Failure-detection (U0.1 finding 2)

    /// AE4 (revised): Stop with pending tool → error briefly → sleeping.
    /// This is the failure-detection heuristic since PostToolUse doesn't fire on tool failure.
    func testStop_withPendingTool_transitionsErrorThenSleeping() {
        sm.handle(event: .preToolUse(.init(sessionId: "x", toolName: "Bash", toolUseId: "t1")))
        XCTAssertTrue(sm.hasPendingTool)

        sm.handle(event: .stop(.init(sessionId: "x", stopHookActive: false)))
        XCTAssertEqual(transitions, [.working, .error])
        XCTAssertFalse(sm.hasPendingTool, "Stop should clear the pending-tool flag")

        let exp = expectation(description: "error -> sleeping")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            XCTAssertEqual(self.transitions, [.working, .error, .sleeping])
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)
    }

    /// UserPromptSubmit should clear a stale pending-tool flag (new turn).
    func testUserPromptSubmit_clearsPendingTool() {
        sm.handle(event: .preToolUse(.init(sessionId: "x", toolName: "Bash", toolUseId: "t1")))
        XCTAssertTrue(sm.hasPendingTool)

        sm.handle(event: .userPromptSubmit(.init(sessionId: "x", prompt: "next turn")))
        XCTAssertFalse(sm.hasPendingTool)
    }

    // MARK: - Forward-compat

    /// Unknown event types don't change state and don't crash.
    func testUnknownEvent_doesNotTransition() {
        sm.handle(event: .userPromptSubmit(.init(sessionId: "x", prompt: "x")))
        let before = sm.currentState
        sm.handle(event: .unknown(name: "PostToolBatch"))
        XCTAssertEqual(sm.currentState, before)
    }

    // MARK: - Transient timer cancellation

    /// A new event arriving before the transient timer fires should cancel it.
    func testNewEvent_cancelsPendingTransientTransition() {
        sm.handle(event: .sessionStart(.init(sessionId: "x", source: "startup", model: nil)))
        XCTAssertEqual(transitions, [.waking])

        // Within the 50ms transient window, fire a UserPromptSubmit.
        sm.handle(event: .userPromptSubmit(.init(sessionId: "x", prompt: "x")))
        XCTAssertEqual(transitions, [.waking, .thinking])

        // After the original transient would have fired, confirm no .idle slipped in.
        let exp = expectation(description: "no auto idle")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            XCTAssertEqual(self.transitions, [.waking, .thinking])
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)
    }
}
#endif
