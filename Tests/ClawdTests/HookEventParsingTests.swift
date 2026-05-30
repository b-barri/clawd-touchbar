#if canImport(XCTest)
import XCTest
@testable import Clawd

/// Tests for HookEvent.parse(json:) using real payloads captured from a live
/// Claude Code session (see docs/u0-hook-log-archive.jsonl in the ideation workspace).
///
/// Note: XCTest is only available with full Xcode, not CommandLineTools. On CLT-only
/// installs the entire file compiles to nothing (canImport guard above). When testing
/// is needed, install Xcode and run: swift test --package-path .
final class HookEventParsingTests: XCTestCase {

    // MARK: - Happy-path: one event per type

    func testSessionStart_parsesSourceAndModel() throws {
        let json = #"""
        {
          "session_id": "ff52e61f-b924-480d-aac3-a4163b11cd12",
          "transcript_path": "/Users/x/.claude/.../session.jsonl",
          "cwd": "/Users/x",
          "hook_event_name": "SessionStart",
          "source": "startup",
          "model": "claude-opus-4-8[1m]"
        }
        """#
        let event = try HookEvent.parse(json: Data(json.utf8))
        guard case .sessionStart(let s) = event else { return XCTFail("expected sessionStart, got \(event)") }
        XCTAssertEqual(s.sessionId, "ff52e61f-b924-480d-aac3-a4163b11cd12")
        XCTAssertEqual(s.source, "startup")
        XCTAssertEqual(s.model, "claude-opus-4-8[1m]")
        XCTAssertEqual(event.name, "SessionStart")
    }

    func testUserPromptSubmit_parsesPrompt() throws {
        let json = #"""
        {
          "session_id": "abc-123",
          "transcript_path": "/Users/x/.claude/.../session.jsonl",
          "cwd": "/Users/x",
          "permission_mode": "bypassPermissions",
          "hook_event_name": "UserPromptSubmit",
          "prompt": "done"
        }
        """#
        let event = try HookEvent.parse(json: Data(json.utf8))
        guard case .userPromptSubmit(let u) = event else { return XCTFail("expected userPromptSubmit, got \(event)") }
        XCTAssertEqual(u.prompt, "done")
    }

    func testPreToolUse_parsesToolNameAndId() throws {
        let json = #"""
        {
          "session_id": "abc",
          "transcript_path": "/x.jsonl",
          "cwd": "/Users/x",
          "permission_mode": "bypassPermissions",
          "effort": {"level": "xhigh"},
          "hook_event_name": "PreToolUse",
          "tool_name": "Bash",
          "tool_input": {"command": "ls", "description": "list files"},
          "tool_use_id": "toolu_xyz"
        }
        """#
        let event = try HookEvent.parse(json: Data(json.utf8))
        guard case .preToolUse(let p) = event else { return XCTFail("expected preToolUse, got \(event)") }
        XCTAssertEqual(p.toolName, "Bash")
        XCTAssertEqual(p.toolUseId, "toolu_xyz")
    }

    func testPostToolUse_parsesDurationMs() throws {
        let json = #"""
        {
          "session_id": "abc",
          "transcript_path": "/x.jsonl",
          "cwd": "/Users/x",
          "permission_mode": "bypassPermissions",
          "effort": {"level": "xhigh"},
          "hook_event_name": "PostToolUse",
          "tool_name": "Bash",
          "tool_input": {"command": "ls"},
          "tool_response": {"stdout": "hi", "stderr": "", "interrupted": false, "isImage": false, "noOutputExpected": false},
          "tool_use_id": "toolu_xyz",
          "duration_ms": 229
        }
        """#
        let event = try HookEvent.parse(json: Data(json.utf8))
        guard case .postToolUse(let p) = event else { return XCTFail("expected postToolUse, got \(event)") }
        XCTAssertEqual(p.toolName, "Bash")
        XCTAssertEqual(p.durationMs, 229)
    }

    func testNotification_permissionPrompt() throws {
        let json = #"""
        {
          "session_id": "abc",
          "transcript_path": "/x.jsonl",
          "cwd": "/Users/x",
          "hook_event_name": "Notification",
          "message": "Claude needs your permission",
          "notification_type": "permission_prompt"
        }
        """#
        let event = try HookEvent.parse(json: Data(json.utf8))
        guard case .notification(let n) = event else { return XCTFail("expected notification, got \(event)") }
        XCTAssertEqual(n.notificationType, "permission_prompt")
        XCTAssertEqual(n.message, "Claude needs your permission")
    }

    func testStop_parsesWithLargeLastAssistantMessage() throws {
        let bigMessage = String(repeating: "x", count: 10_000)
        let json = #"""
        {
          "session_id": "abc",
          "transcript_path": "/x.jsonl",
          "cwd": "/Users/x",
          "permission_mode": "bypassPermissions",
          "effort": {"level": "xhigh"},
          "hook_event_name": "Stop",
          "stop_hook_active": false,
          "last_assistant_message": "\#(bigMessage)",
          "background_tasks": [],
          "session_crons": []
        }
        """#
        let event = try HookEvent.parse(json: Data(json.utf8))
        guard case .stop(let s) = event else { return XCTFail("expected stop, got \(event)") }
        XCTAssertEqual(s.stopHookActive, false)
        XCTAssertEqual(s.sessionId, "abc")
    }

    // MARK: - Forward-compat: unknown event types do not throw

    func testUnknownEventName_returnsUnknown_doesNotThrow() throws {
        let json = #"""
        {
          "session_id": "abc",
          "transcript_path": "/x.jsonl",
          "cwd": "/Users/x",
          "hook_event_name": "PostToolBatch"
        }
        """#
        let event = try HookEvent.parse(json: Data(json.utf8))
        guard case .unknown(let name) = event else { return XCTFail("expected unknown, got \(event)") }
        XCTAssertEqual(name, "PostToolBatch")
        XCTAssertEqual(event.name, "PostToolBatch")
    }

    // MARK: - Failure modes

    func testMalformedJSON_throws() {
        let badJSON = "{not valid json}"
        XCTAssertThrowsError(try HookEvent.parse(json: Data(badJSON.utf8)))
    }

    func testMissingHookEventName_throws() {
        let json = #"""
        {"session_id": "abc"}
        """#
        XCTAssertThrowsError(try HookEvent.parse(json: Data(json.utf8)))
    }

    func testKnownEventMissingRequiredField_throws() {
        // PreToolUse without tool_name
        let json = #"""
        {
          "session_id": "abc",
          "transcript_path": "/x.jsonl",
          "cwd": "/Users/x",
          "hook_event_name": "PreToolUse",
          "tool_use_id": "toolu_xyz"
        }
        """#
        XCTAssertThrowsError(try HookEvent.parse(json: Data(json.utf8)))
    }

    // MARK: - HTTP body extraction (HookListener helper)

    func testExtractHTTPBody_splitsOnDoubleCRLF() {
        let request = "POST /event HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Length: 12\r\n\r\n{\"a\":\"b\"}"
        let body = HookListener.extractHTTPBody(Data(request.utf8))
        XCTAssertNotNil(body)
        XCTAssertEqual(String(data: body!, encoding: .utf8), "{\"a\":\"b\"}")
    }

    func testExtractHTTPBody_returnsNilWhenNoSeparator() {
        let request = "POST /event HTTP/1.1\r\nNo body separator here"
        XCTAssertNil(HookListener.extractHTTPBody(Data(request.utf8)))
    }
}
#endif

