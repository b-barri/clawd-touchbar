import AppKit
import Foundation

/// First-launch onboarding window. Shows the hooks snippet for the user to paste
/// into ~/.claude/settings.json, with a "Copy" button. Passively listens for the
/// first real hook event to confirm the wiring works, then sets
/// UserDefaults.onboardingComplete = true and dismisses.
///
/// Plan reference: U6. Per U0.1 finding 1 (hooks hot-reload), the copy does NOT
/// instruct the user to restart Claude Code — "save and send another message" is
/// the verification step.
final class OnboardingWindow: NSWindowController {

    /// UserDefaults key for "user has completed onboarding". Once true, the window
    /// never shows again. Reset by deleting ~/Library/Preferences/<bundleid>.plist.
    static let userDefaultsKey = "onboardingComplete"

    enum SnippetVariant: String {
        /// Complete top-level `{"hooks": {...}}` for users with no existing hooks.
        case freshFile
        /// Just the `"hooks": {...}` mapping — user merges into existing settings.json.
        case mergeIntoExisting
    }

    private var statusLabel: NSTextField!
    private var snippetView: NSTextView!
    private var instructionLabel: NSTextField!
    private var variantSegment: NSSegmentedControl!
    private var copyButton: NSButton!
    private var dismissButton: NSButton!
    private var observer: NSObjectProtocol?

    /// Decide whether to show onboarding on launch. Reads UserDefaults and the
    /// presence of ~/.claude/settings.json (to default variant choice).
    static func shouldShowOnLaunch() -> Bool {
        return !UserDefaults.standard.bool(forKey: userDefaultsKey)
    }

    /// Best-effort detect whether the user already has a `hooks` key. If yes,
    /// default to merge variant. If file missing/unparseable, default to fresh.
    static func detectDefaultVariant() -> SnippetVariant {
        let path = (NSHomeDirectory() as NSString)
            .appendingPathComponent(".claude/settings.json")
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else {
            return .freshFile
        }
        guard
            let json = try? JSONSerialization.jsonObject(with: data),
            let dict = json as? [String: Any],
            dict["hooks"] != nil
        else {
            return .freshFile
        }
        return .mergeIntoExisting
    }

    convenience init() {
        let frame = NSRect(x: 0, y: 0, width: 560, height: 520)
        let style: NSWindow.StyleMask = [.titled, .closable]
        let window = NSWindow(contentRect: frame, styleMask: style, backing: .buffered, defer: false)
        window.title = "clawd-touchbar — one more step"
        window.isReleasedWhenClosed = false
        window.center()
        self.init(window: window)
        buildUI()
        startObserving()
        refreshSnippet()
    }

    deinit {
        if let observer = observer {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    // MARK: - UI construction

    private func buildUI() {
        guard let content = window?.contentView else { return }

        let heading = NSTextField(labelWithString: "Connect to Claude Code")
        heading.font = NSFont.systemFont(ofSize: 20, weight: .semibold)
        heading.frame = NSRect(x: 24, y: 472, width: 512, height: 28)
        content.addSubview(heading)

        let body = NSTextField(wrappingLabelWithString:
            "Paste this into ~/.claude/settings.json, save the file, and send a message in any claude session. Clawd will react and this window will close automatically.")
        body.font = NSFont.systemFont(ofSize: 13)
        body.textColor = .secondaryLabelColor
        body.frame = NSRect(x: 24, y: 422, width: 512, height: 42)
        content.addSubview(body)

        variantSegment = NSSegmentedControl(labels: ["Fresh file", "Add to existing"],
                                            trackingMode: .selectOne,
                                            target: self,
                                            action: #selector(variantChanged))
        let defaultVariant = OnboardingWindow.detectDefaultVariant()
        variantSegment.selectedSegment = (defaultVariant == .freshFile) ? 0 : 1
        variantSegment.frame = NSRect(x: 24, y: 386, width: 280, height: 26)
        content.addSubview(variantSegment)

        instructionLabel = NSTextField(wrappingLabelWithString: "")
        instructionLabel.font = NSFont.systemFont(ofSize: 12)
        instructionLabel.textColor = .secondaryLabelColor
        instructionLabel.frame = NSRect(x: 24, y: 348, width: 512, height: 32)
        content.addSubview(instructionLabel)

        let scroll = NSScrollView(frame: NSRect(x: 24, y: 108, width: 512, height: 232))
        scroll.borderType = .lineBorder
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = false

        snippetView = NSTextView(frame: scroll.bounds)
        snippetView.isEditable = false
        snippetView.isRichText = false
        snippetView.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        snippetView.textContainerInset = NSSize(width: 8, height: 8)
        snippetView.backgroundColor = NSColor(white: 0.97, alpha: 1.0)
        scroll.documentView = snippetView
        content.addSubview(scroll)

        copyButton = NSButton(title: "Copy snippet", target: self, action: #selector(copyTapped))
        copyButton.bezelStyle = .rounded
        copyButton.frame = NSRect(x: 24, y: 68, width: 140, height: 28)
        content.addSubview(copyButton)

        statusLabel = NSTextField(labelWithString: "Waiting for first hook event from Claude Code…")
        statusLabel.font = NSFont.systemFont(ofSize: 13)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.frame = NSRect(x: 24, y: 32, width: 400, height: 20)
        content.addSubview(statusLabel)

        dismissButton = NSButton(title: "Dismiss", target: self, action: #selector(dismissTapped))
        dismissButton.bezelStyle = .rounded
        dismissButton.frame = NSRect(x: 446, y: 28, width: 90, height: 28)
        dismissButton.isHidden = true
        content.addSubview(dismissButton)
    }

    // MARK: - Snippet generation

    private var currentVariant: SnippetVariant {
        variantSegment.selectedSegment == 0 ? .freshFile : .mergeIntoExisting
    }

    private func refreshSnippet() {
        snippetView.string = OnboardingWindow.snippetForClipboard(variant: currentVariant)
        instructionLabel.stringValue = OnboardingWindow.instructionText(variant: currentVariant)
    }

    /// The 6 hook event types we handle. Public so tests and instruction text
    /// can reference them without drift.
    static let handledEvents = ["SessionStart", "UserPromptSubmit", "PreToolUse",
                                "PostToolUse", "Notification", "Stop"]

    /// Human-readable instruction shown above the snippet. Tells the user what
    /// to do with what's in the box.
    static func instructionText(variant: SnippetVariant) -> String {
        switch variant {
        case .freshFile:
            return "Save the block below as ~/.claude/settings.json. If the file already exists, switch to “Add to existing” to avoid overwriting your config."
        case .mergeIntoExisting:
            return "Add the entry below to each of these 6 events in your settings.json hooks: \(handledEvents.joined(separator: ", ")). If an event doesn't exist yet, add the key with this entry as its only matcher."
        }
    }

    /// The hooks-config JSON the user pastes — pure JSON, no comments, parseable
    /// by `JSONSerialization`. Public + static so tests can validate it without
    /// instantiating the window.
    ///
    /// Fresh variant: full `{"hooks": {...}}` with all 6 event types pre-wired.
    /// Merge variant: just the single matcher-group entry — user adds it to each
    /// event's array. Smaller and safer (can't accidentally clobber existing hooks).
    ///
    /// Uses `--data-binary @-` so multi-KB Stop payloads with quotes/newlines
    /// pass through verbatim.
    static func snippetForClipboard(variant: SnippetVariant) -> String {
        let curl = "curl -s -X POST -H 'Content-Type: application/json' --data-binary @- http://127.0.0.1:53777/event"

        let matcherEntry: [String: Any] = [
            "matcher": "",
            "hooks": [
                [
                    "type": "command",
                    "command": curl
                ]
            ]
        ]

        let payload: Any
        switch variant {
        case .freshFile:
            var hooks: [String: Any] = [:]
            for event in handledEvents {
                hooks[event] = [matcherEntry]
            }
            payload = ["hooks": hooks]
        case .mergeIntoExisting:
            payload = matcherEntry
        }

        let pretty = (try? JSONSerialization.data(
            withJSONObject: payload,
            options: [.prettyPrinted, .sortedKeys]
        )).flatMap { String(data: $0, encoding: .utf8) } ?? ""
        return pretty
    }

    // MARK: - Actions

    @objc private func variantChanged() {
        refreshSnippet()
    }

    @objc private func copyTapped() {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(snippetView.string, forType: .string)
        copyButton.title = "✓ Copied"
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            self?.copyButton.title = "Copy snippet"
        }
    }

    @objc private func dismissTapped() {
        window?.close()
    }

    // MARK: - Hook observation

    private func startObserving() {
        observer = NotificationCenter.default.addObserver(
            forName: HookListener.hookReceivedNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.markConnected()
        }
    }

    private func markConnected() {
        guard !UserDefaults.standard.bool(forKey: OnboardingWindow.userDefaultsKey) else { return }
        UserDefaults.standard.set(true, forKey: OnboardingWindow.userDefaultsKey)
        statusLabel.stringValue = "✓ Connected! Clawd is now reacting to Claude Code."
        statusLabel.textColor = .systemGreen
        dismissButton.isHidden = false
    }
}
