#if canImport(XCTest)
import XCTest
@testable import Clawd

/// Tests for StateMachine — covers brainstorm AE1–AE6 plus a few edge cases.
/// Uses short timings (0.05s) so tests don't wait the real 2-3 second auto-transitions.
final class StateMachineTests: XCTestCase {

    private var transitions: [ClawdState] = []
    /// v2: tools observed per transition. Same length as `transitions`. nil for
    /// non-PreToolUse events (and for the auto-fired transient transitions).
    private var toolsObserved: [String?] = []
    private var sm: StateMachine!

    private let fastTimings = StateMachine.Timings(
        wakingToIdle: 0.05,
        happyToIdle: 0.05,
        errorToSleeping: 0.05,
        awaitingToSleeping: 0.05
    )

    override func setUp() {
        super.setUp()
        transitions = []
        toolsObserved = []
        sm = StateMachine(timings: fastTimings) { [weak self] state, tool in
            self?.transitions.append(state)
            self?.toolsObserved.append(tool)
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

    /// v2.3 (revised AE5): permission_prompt now routes to `.asking`, not `.notification`.
    /// Unified "needs your response" signal across permission prompts and blocking tools.
    func testNotificationPermissionPrompt_transitionsToAsking_andPersists() {
        sm.handle(event: .notification(.init(sessionId: "x", notificationType: "permission_prompt", message: nil)))
        XCTAssertEqual(transitions, [.asking])

        // No auto-transition — let timer window pass and confirm state hasn't moved.
        let exp = expectation(description: "no auto transition")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            XCTAssertEqual(self.transitions, [.asking])
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)
    }

    /// Notifications other than permission_prompt are no-ops in v1.
    func testNotification_otherType_isNoOp() {
        sm.handle(event: .notification(.init(sessionId: "x", notificationType: "some_other_type", message: nil)))
        XCTAssertEqual(transitions, [])
    }

    /// v2 (revised AE6): clean Stop (no pending tool) → awaiting → sleeping after timer.
    /// v1 routed clean Stop directly to sleeping, which read as "session over" at
    /// the exact moment the user was supposed to type the next prompt.
    func testStop_withoutPendingTool_transitionsToAwaiting_thenAutoSleeping() {
        sm.handle(event: .stop(.init(sessionId: "x", stopHookActive: false)))
        XCTAssertEqual(transitions, [.awaiting])
        XCTAssertEqual(sm.currentState, .awaiting)

        let exp = expectation(description: "awaiting → sleeping")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            XCTAssertEqual(self.transitions, [.awaiting, .sleeping])
            XCTAssertEqual(self.sm.currentState, .sleeping)
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)
    }

    /// v2: UserPromptSubmit during awaiting → thinking, cancels the awaiting → sleeping timer.
    /// This is the "Claude finished, user typed before walking away" path.
    func testAwaiting_clearedByUserPromptSubmit_cancelsAutoSleeping() {
        sm.handle(event: .stop(.init(sessionId: "x", stopHookActive: false)))
        XCTAssertEqual(transitions, [.awaiting])

        // Within the awaiting → sleeping window, the user sends another prompt.
        sm.handle(event: .userPromptSubmit(.init(sessionId: "x", prompt: "next turn")))
        XCTAssertEqual(transitions, [.awaiting, .thinking])

        // After the original transient would have fired, confirm no .sleeping slipped in.
        let exp = expectation(description: "no auto sleeping")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            XCTAssertEqual(self.transitions, [.awaiting, .thinking])
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)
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

    // MARK: - v2: Tool-aware working state

    /// v2 R5: PreToolUse threads `tool_name` through the setState closure so
    /// SpriteAnimator can pick a tool-specific sprite.
    func testPreToolUse_threadsToolNameToSetState() {
        sm.handle(event: .preToolUse(.init(sessionId: "x", toolName: "Bash", toolUseId: "t1")))
        XCTAssertEqual(transitions, [.working])
        XCTAssertEqual(toolsObserved, ["Bash"])
    }

    /// v2 R6: Unknown tools still route to `.working`; the tool name is forwarded
    /// to the animator unchanged, which falls back to round-robin internally.
    func testPreToolUse_unknownTool_routesToWorkingWithToolNamePassed() {
        sm.handle(event: .preToolUse(.init(sessionId: "x", toolName: "FancyNewTool", toolUseId: "t1")))
        XCTAssertEqual(transitions, [.working])
        XCTAssertEqual(toolsObserved, ["FancyNewTool"])
    }

    /// v2: Non-PreToolUse events pass nil for tool — sprite selection uses the
    /// per-state pool (or override map) without a tool hint.
    func testNonPreToolUseEvents_passNilTool() {
        sm.handle(event: .userPromptSubmit(.init(sessionId: "x", prompt: "x")))
        sm.handle(event: .postToolUse(.init(sessionId: "x", toolName: "Bash", toolUseId: "t1", durationMs: nil)))
        sm.handle(event: .stop(.init(sessionId: "x", stopHookActive: false)))
        // .thinking from prompt, .happy from postToolUse, .awaiting from stop.
        XCTAssertEqual(transitions, [.thinking, .happy, .awaiting])
        XCTAssertEqual(toolsObserved, [nil, nil, nil])
    }

    /// v2: When happy/awaiting timers fire and auto-transition to idle/sleeping,
    /// the transient passes nil tool (no tool context survives across the timer).
    func testTransientTransitions_passNilTool() {
        sm.handle(event: .preToolUse(.init(sessionId: "x", toolName: "Bash", toolUseId: "t1")))
        sm.handle(event: .postToolUse(.init(sessionId: "x", toolName: "Bash", toolUseId: "t1", durationMs: 42)))
        XCTAssertEqual(toolsObserved, ["Bash", nil])  // working w/ tool, happy w/o

        let exp = expectation(description: "transient idle has nil tool")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
            XCTAssertEqual(self.transitions, [.working, .happy, .idle])
            XCTAssertEqual(self.toolsObserved, ["Bash", nil, nil])
            exp.fulfill()
        }
        wait(for: [exp], timeout: 1.0)
    }

    // MARK: - v2.3: Asking state (blocking-on-user signals)

    /// AskUserQuestion is a blocking-on-user tool — should route to .asking, not .working.
    /// And must NOT set hasPendingTool (the user's slow reply is not a tool failure).
    func testPreToolUse_AskUserQuestion_routesToAsking_noPendingTool() {
        sm.handle(event: .preToolUse(.init(sessionId: "x", toolName: "AskUserQuestion", toolUseId: "t1")))
        XCTAssertEqual(transitions, [.asking])
        XCTAssertEqual(toolsObserved, ["AskUserQuestion"])
        XCTAssertFalse(sm.hasPendingTool, "Blocking tools must not set hasPendingTool")
    }

    /// ExitPlanMode is also a blocking-on-user tool — same routing.
    func testPreToolUse_ExitPlanMode_routesToAsking_noPendingTool() {
        sm.handle(event: .preToolUse(.init(sessionId: "x", toolName: "ExitPlanMode", toolUseId: "t1")))
        XCTAssertEqual(transitions, [.asking])
        XCTAssertFalse(sm.hasPendingTool)
    }

    /// Non-blocking tools (Bash, Write, etc.) still route to .working with hasPendingTool=true.
    /// Regression guard: the blocking-tool branch must not affect regular tool routing.
    func testPreToolUse_NonBlockingTool_stillRoutesToWorking_withPendingTool() {
        sm.handle(event: .preToolUse(.init(sessionId: "x", toolName: "Bash", toolUseId: "t1")))
        XCTAssertEqual(transitions, [.working])
        XCTAssertTrue(sm.hasPendingTool)
    }

    /// Stop after a blocking tool PreToolUse must NOT trigger the error path,
    /// because hasPendingTool wasn't set. Should route to .awaiting like a clean Stop.
    func testStop_afterBlockingToolPreToolUse_routesToAwaiting_notError() {
        sm.handle(event: .preToolUse(.init(sessionId: "x", toolName: "AskUserQuestion", toolUseId: "t1")))
        sm.handle(event: .stop(.init(sessionId: "x", stopHookActive: false)))
        XCTAssertEqual(transitions, [.asking, .awaiting])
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
