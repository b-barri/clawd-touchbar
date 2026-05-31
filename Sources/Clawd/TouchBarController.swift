import AppKit

final class TouchBarController {
    static let shared = TouchBarController()

    private let trayIdentifier = NSTouchBarItem.Identifier("dev.bhavya.clawd-touchbar.tray")
    private let modalIdentifier = NSTouchBarItem.Identifier("dev.bhavya.clawd-touchbar.modal-stage")

    private var trayItem: NSCustomTouchBarItem?
    private var modalTouchBar: NSTouchBar?
    private var heartbeatTimer: Timer?
    private var walkTimer: Timer?

    // v2 layout: Clawd takes only the left region of the app area, Control Strip
    // stays visible on the right (with our tray item visible inside it). Total Touch
    // Bar width on M1 13" MBP is ~1085pt; expanded Control Strip eats ~250pt; an
    // escape button on the left eats ~80pt; that leaves ~755pt for the app region.
    // 600pt keeps Clawd well clear of the Control Strip boundary at all times.
    private let stageWidth: CGFloat = 600
    private let stageHeight: CGFloat = 60     // modal allows past 30pt cap (verified up to 80pt)
    // Clawd is smaller than the stage so sprite content that extends above his head
    // (thought bubbles, alert "!", question "?") has room to render without
    // clipping at the stage's top edge. v2.3: bumped to 52pt tall so the asking
    // sprite's "?" symbol (which sits at the very top of its bounding box) doesn't
    // get clipped at the imageView's top boundary.
    private let clawdWidth: CGFloat = 60
    private let clawdHeight: CGFloat = 48
    // Visible character sits in the upper portion of the image's bounding box
    // (the box includes high-reaching frames). Offset down to clawdY=0 brings
    // Clawd's body to the visible center.
    private var clawdY: CGFloat { 0 }

    private let imageView = NSImageView()
    private lazy var animator = SpriteAnimator(imageView: imageView)

    // Walking animation state
    private var clawdX: CGFloat = 0
    private var walkDirection: CGFloat = 1  // 1 = right, -1 = left
    private let walkSpeed: CGFloat = 0.5    // points per tick

    func install() {
        installControlStripTray()
        presentModalStage()
        startHeartbeat()
        startWalking()
        animator.set(state: .idle, animated: false)
    }

    /// Drive the visible state. Called by U5's state machine in response to hook events.
    /// v2: `tool` is the Claude Code tool name from PreToolUse — when present, the
    /// animator routes to a tool-specific sprite (Bash → typing, Write/Edit →
    /// building, Read → reading). Unknown tools and other events pass nil and use
    /// the existing per-state pool round-robin.
    func set(state: ClawdState, tool: String? = nil) {
        animator.set(state: state, tool: tool)
    }

    func cleanup() {
        heartbeatTimer?.invalidate(); heartbeatTimer = nil
        walkTimer?.invalidate(); walkTimer = nil
        if let bar = modalTouchBar {
            NSTouchBarPrivate.dismissSystemModal(touchBar: bar)
        }
        if let item = trayItem {
            NSTouchBarItemPrivate.removeSystemTrayItem(item)
            DFRElementSetControlStripPresenceForIdentifier(trayIdentifier.rawValue as NSString, false)
        }
        trayItem = nil
        modalTouchBar = nil
    }

    // MARK: - Control Strip anchor

    /// Minimal tray item required as the anchor for the modal Touch Bar API. The
    /// modal-present call passes this identifier so the system knows which tray slot
    /// "owns" the modal presentation.
    private func installControlStripTray() {
        let item = NSCustomTouchBarItem(identifier: trayIdentifier)
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 30, height: 30))
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.systemOrange.cgColor
        view.layer?.cornerRadius = 4
        item.view = view

        NSTouchBarItemPrivate.addSystemTrayItem(item)
        DFRElementSetControlStripPresenceForIdentifier(trayIdentifier.rawValue as NSString, true)
        trayItem = item
    }

    // MARK: - Modal stage

    /// Builds a wide NSTouchBar containing one full-width white "stage" with Clawd
    /// inside, and presents it via the private modal Touch Bar API. The presentation
    /// overrides whatever the focused app's Touch Bar would normally show.
    private func presentModalStage() {
        let stage = NSCustomTouchBarItem(identifier: modalIdentifier)

        let container = NSView(frame: NSRect(x: 0, y: 0, width: stageWidth, height: stageHeight))
        container.wantsLayer = true
        // Dark navy — a "night sky" Clawd habitat, contrasts orange character well
        container.layer?.backgroundColor = NSColor(srgbRed: 0.10, green: 0.10, blue: 0.18, alpha: 1.0).cgColor

        clawdX = (stageWidth - clawdWidth) / 2  // start centered horizontally
        imageView.frame = NSRect(
            x: clawdX,
            y: clawdY + animator.currentYOffset,  // v2.4: per-sprite offset
            width: clawdWidth,
            height: clawdHeight
        )
        container.addSubview(imageView)

        stage.view = container

        let bar = NSTouchBar()
        bar.defaultItemIdentifiers = [modalIdentifier]
        bar.templateItems = [stage]
        modalTouchBar = bar

        // v2: placement 0 = modal lives in the app region only; Control Strip stays
        // visible on the right. v1 used placement 1, which hides the Control Strip.
        NSTouchBarPrivate.presentSystemModal(
            touchBar: bar,
            placement: 0,
            systemTrayItemIdentifier: trayIdentifier
        )
    }

    // MARK: - Walking animation

    /// Animates Clawd's horizontal position across the stage. Combined with the GIF's
    /// own frame animation (auto-played via NSImageView.animates = true), gives the
    /// impression of Clawd strolling left and right. Pattern adapted from
    /// avatsaev/touchbar_nyancat's NyanCatCanvas.
    private func startWalking() {
        let timer = Timer(timeInterval: 0.03, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.clawdX += self.walkSpeed * self.walkDirection
            if self.clawdX >= self.stageWidth - self.clawdWidth {
                self.clawdX = self.stageWidth - self.clawdWidth
                self.walkDirection = -1
            } else if self.clawdX <= 0 {
                self.clawdX = 0
                self.walkDirection = 1
            }
            self.imageView.frame = NSRect(
                x: self.clawdX,
                y: self.clawdY + self.animator.currentYOffset,  // v2.4
                width: self.clawdWidth, height: self.clawdHeight
            )
        }
        RunLoop.main.add(timer, forMode: .common)
        walkTimer = timer
    }

    // MARK: - Heartbeat

    /// Re-asserts Control Strip presence every 60s. Addresses the sleep/wake
    /// item-eviction failure mode. Does NOT recover from a full ControlStrip daemon
    /// crash (macOS Tahoe regression) — that requires `killall ControlStrip`.
    private func startHeartbeat() {
        let timer = Timer(timeInterval: 60.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            DFRElementSetControlStripPresenceForIdentifier(self.trayIdentifier.rawValue as NSString, true)
        }
        RunLoop.main.add(timer, forMode: .common)
        heartbeatTimer = timer
    }
}
