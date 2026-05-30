import AppKit

final class TouchBarController {
    static let shared = TouchBarController()

    private let identifier = NSTouchBarItem.Identifier("dev.bhavya.clawd-touchbar")
    private var item: NSCustomTouchBarItem?
    private var heartbeatTimer: Timer?
    private let imageView = NSImageView()
    private lazy var animator = SpriteAnimator(imageView: imageView)

    func installControlStripItem() {
        let newItem = NSCustomTouchBarItem(identifier: identifier)

        // 150x30 slot reserves generous horizontal real estate so the animated Clawd
        // GIF has presence in the Control Strip. Touch Bar items can be wider than tall;
        // the 30pt height is a hardware cap. Image stays aspect-preserved and centered
        // horizontally via NSImageView's default alignment.
        imageView.frame = NSRect(x: 0, y: 0, width: 150, height: 30)
        animator.set(state: .idle, animated: false)
        newItem.view = imageView

        NSTouchBarItemPrivate.addSystemTrayItem(newItem)
        DFRElementSetControlStripPresenceForIdentifier(identifier.rawValue as NSString, true)

        item = newItem
        startHeartbeat()
    }

    /// Drive the visible state. Called by U5's state machine in response to hook events.
    func set(state: ClawdState) {
        animator.set(state: state)
    }

    func cleanup() {
        heartbeatTimer?.invalidate()
        heartbeatTimer = nil
        if let item = item {
            NSTouchBarItemPrivate.removeSystemTrayItem(item)
            DFRElementSetControlStripPresenceForIdentifier(identifier.rawValue as NSString, false)
        }
        item = nil
    }

    // Re-asserts Control Strip presence every 60s. Addresses the documented sleep/wake
    // item-eviction failure mode shared by Pock and MTMR. Does NOT recover from a full
    // ControlStrip daemon crash (macOS Tahoe regression) — that requires `killall ControlStrip`.
    private func startHeartbeat() {
        let timer = Timer(timeInterval: 60.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            DFRElementSetControlStripPresenceForIdentifier(self.identifier.rawValue as NSString, true)
        }
        RunLoop.main.add(timer, forMode: .common)
        heartbeatTimer = timer
    }
}
