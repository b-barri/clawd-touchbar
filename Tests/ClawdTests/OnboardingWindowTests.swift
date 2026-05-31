#if canImport(XCTest)
import XCTest
@testable import Clawd

/// Tests for OnboardingWindow's snippet generation. Per the plan (U6 Test
/// scenarios), the clipboard snippet must be valid JSON parseable by
/// `JSONSerialization` — otherwise the user pastes broken settings.json and
/// hooks never fire.
///
/// We cannot test the NSWindow itself (would need a UI test target). The
/// pure snippet logic is what matters for correctness; the UI is taste.
final class OnboardingWindowTests: XCTestCase {

    // MARK: - Snippet validity

    func testFreshFileSnippet_isValidJSON() throws {
        let snippet = OnboardingWindow.snippetForClipboard(variant: .freshFile)
        let data = Data(snippet.utf8)
        let parsed = try JSONSerialization.jsonObject(with: data)
        guard let dict = parsed as? [String: Any] else {
            return XCTFail("Expected top-level dict, got \(type(of: parsed))")
        }
        XCTAssertNotNil(dict["hooks"], "Fresh-file variant must have a top-level 'hooks' key")
    }

    func testMergeSnippet_isValidJSON_andIsSingleMatcherEntry() throws {
        let snippet = OnboardingWindow.snippetForClipboard(variant: .mergeIntoExisting)
        let data = Data(snippet.utf8)
        let parsed = try JSONSerialization.jsonObject(with: data)
        guard let dict = parsed as? [String: Any] else {
            return XCTFail("Expected top-level dict, got \(type(of: parsed))")
        }
        // Merge variant deliberately is just ONE matcher entry — user pastes it
        // into each event's array, so they can't accidentally clobber existing hooks.
        XCTAssertEqual(dict["matcher"] as? String, "", "Merge entry must have empty matcher (match all)")
        XCTAssertNotNil(dict["hooks"], "Merge entry must have an inner 'hooks' array")
        XCTAssertNil(dict["SessionStart"], "Merge entry must NOT include event keys (that's the fresh variant)")
    }

    func testSnippet_includesAllSixEventTypes() throws {
        let snippet = OnboardingWindow.snippetForClipboard(variant: .freshFile)
        let parsed = try JSONSerialization.jsonObject(with: Data(snippet.utf8)) as! [String: Any]
        let hooks = parsed["hooks"] as! [String: Any]
        let expectedEvents = ["SessionStart", "UserPromptSubmit", "PreToolUse",
                              "PostToolUse", "Notification", "Stop"]
        for event in expectedEvents {
            XCTAssertNotNil(hooks[event], "Snippet missing event type: \(event)")
        }
    }

    func testSnippet_usesDataBinaryForStdinPassthrough() {
        // --data-binary @- is the robust pipe — naive -d "$(cat)" would break on
        // 50KB Stop payloads with embedded quotes. This is a regression guard.
        let snippet = OnboardingWindow.snippetForClipboard(variant: .freshFile)
        XCTAssertTrue(snippet.contains("--data-binary @-"),
                      "Snippet must use --data-binary @- to handle multi-KB hook payloads safely")
        XCTAssertFalse(snippet.contains("$(cat)"),
                       "Snippet must NOT use $(cat) — shell escapes break on large/special-char payloads")
    }

    func testSnippet_targetsLocalhostListenerPort() {
        let snippet = OnboardingWindow.snippetForClipboard(variant: .freshFile)
        XCTAssertTrue(snippet.contains("127.0.0.1:53777"),
                      "Snippet must POST to the listener bound in HookListener.swift")
    }

    // MARK: - Round-trip: parsed payload survives HookEvent decoding

    /// Sanity check: the curl command we tell users to install will produce
    /// payloads our HookEvent parser can handle. We don't run curl in the
    /// test — just verify the matcher-shape doesn't accidentally mangle JSON
    /// (e.g., by being unparseable by our own JSON pipeline).
    func testEachEventEntry_hasCommandTypeAndCurl() throws {
        let snippet = OnboardingWindow.snippetForClipboard(variant: .freshFile)
        let parsed = try JSONSerialization.jsonObject(with: Data(snippet.utf8)) as! [String: Any]
        let hooks = parsed["hooks"] as! [String: Any]
        for (event, value) in hooks {
            let matchers = value as! [[String: Any]]
            XCTAssertEqual(matchers.count, 1, "\(event) should have one matcher group")
            let group = matchers[0]
            XCTAssertEqual(group["matcher"] as? String, "", "\(event) matcher should be empty (match all)")
            let inner = group["hooks"] as! [[String: Any]]
            XCTAssertEqual(inner[0]["type"] as? String, "command", "\(event) hook must be type:command")
            XCTAssertTrue((inner[0]["command"] as? String)?.contains("curl") == true,
                          "\(event) command must invoke curl")
        }
    }

    // MARK: - Instruction text

    func testInstructionText_differsBetweenVariants() {
        let fresh = OnboardingWindow.instructionText(variant: .freshFile)
        let merge = OnboardingWindow.instructionText(variant: .mergeIntoExisting)
        XCTAssertNotEqual(fresh, merge, "Instructions should change based on variant")
        XCTAssertTrue(fresh.lowercased().contains("save"), "Fresh-file instructions should mention saving")
        XCTAssertTrue(merge.lowercased().contains("merge"), "Merge instructions should mention merging")
    }
}
#endif
