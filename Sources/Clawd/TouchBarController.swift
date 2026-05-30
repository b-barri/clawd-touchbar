import AppKit

final class TouchBarController {
    static let shared = TouchBarController()

    private let identifier = NSTouchBarItem.Identifier("dev.bhavya.clawd-touchbar")
    private var item: NSCustomTouchBarItem?
    private var heartbeatTimer: Timer?
    private let imageView = NSImageView()

    func installControlStripItem() {
        let newItem = NSCustomTouchBarItem(identifier: identifier)

        imageView.image = placeholderImage()
        imageView.imageScaling = .scaleProportionallyDown
        imageView.frame = NSRect(x: 0, y: 0, width: 30, height: 30)
        newItem.view = imageView

        NSTouchBarItemPrivate.addSystemTrayItem(newItem)
        DFRElementSetControlStripPresenceForIdentifier(identifier.rawValue as NSString, true)

        item = newItem
        startHeartbeat()
    }

    func updateImage(_ image: NSImage) {
        imageView.image = image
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

    // Placeholder until U3 brings real sprites. Same orange rounded square as the smoke test.
    private func placeholderImage() -> NSImage {
        let size = NSSize(width: 30, height: 30)
        let image = NSImage(size: size)
        image.lockFocus()
        let path = NSBezierPath(roundedRect: NSRect(origin: .zero, size: size), xRadius: 4, yRadius: 4)
        NSColor.systemOrange.setFill()
        path.fill()
        image.unlockFocus()
        return image
    }
}
