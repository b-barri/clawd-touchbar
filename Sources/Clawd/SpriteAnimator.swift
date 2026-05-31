import AppKit
import QuartzCore

/// Loads sprite GIFs from per-state subdirectories in the bundle Resources/sprites/.
/// Each state has a *pool* of one or more GIFs; on state change, round-robin picks
/// the next pool member so Clawd visually varies even when the state hasn't.
///
/// Directory layout in bundle: Contents/Resources/sprites/<state>/*.gif
final class SpriteAnimator {
    private let imageView: NSImageView
    private var pools: [ClawdState: [URL]] = [:]
    private var poolCursors: [ClawdState: Int] = [:]
    private var imageCache: [URL: NSImage] = [:]
    private var currentState: ClawdState?

    /// Cross-fade duration between state changes. ~150ms reads as "alive but not jarring".
    private let fadeDuration: CFTimeInterval = 0.15

    /// v2: Tools that get a specific sprite during `.working`. Path is relative to
    /// `Bundle.main/sprites/`. Tools NOT in this map fall back to round-robin in
    /// the `.working` pool — forward-compat for any new Claude Code tool.
    ///
    /// Bash → typing (keyboard), Write/Edit → building (hammer + hard hat),
    /// Read → idle-reading (reused from idle pool, no asset duplication).
    private static let toolSpriteOverrides: [String: String] = [
        "Bash":  "working/clawd-typing.gif",
        "Write": "working/clawd-building.gif",
        "Edit":  "working/clawd-building.gif",
        "Read":  "idle/clawd-idle-reading.gif",
    ]

    /// v2: States that always show one specific sprite, bypassing the per-state
    /// pool (which may not exist). `.awaiting` reuses `idle/clawd-bubble.gif`
    /// because the thought-bubble pose reads as "expecting a reply." `.asking`
    /// (v2.5) uses `notification/clawd-notification.gif` (the lightbulb pose) —
    /// "I have something for you" is the natural fit for blocking-on-user signals.
    private static let stateSpriteOverrides: [ClawdState: String] = [
        .awaiting: "idle/clawd-bubble.gif",
        .asking:   "notification/clawd-notification.gif",
    ]

    /// v2.4: Per-sprite vertical offset in points. Compensates for sprites whose
    /// source aspect ratio doesn't match the imageView's, leaving asymmetric
    /// padding when `.resizeAspect` doesn't center cleanly. Positive shifts up,
    /// negative shifts down (standard NSView coords). Keyed by filename only —
    /// filenames are unique across the bundle.
    private static let spriteYOffsets: [String: CGFloat] = [
        // 164x93 (aspect 1.76) is much wider than the imageView; scaled image is
        // ~60x34 in a 60x48 frame, with 14pt vertical padding. Layer rendering
        // top-aligns it, leaving the empty padding visible at the bottom. Shift
        // the imageView down to push the image into the container's lower half.
        "clawd-headphones-groove.gif": -6,
        // The juggling balls reach the top edge of the source's union bounding box.
        // On the Touch Bar's small render, the balls land at the imageView's top
        // and get clipped. Shift the imageView down so the balls have headroom.
        "clawd-conducting.gif": -6,
        // The thinking pose's top (thought bubble / hand to chin) reaches the top
        // edge of the source's bounding box; same clipping pattern as conducting.
        "clawd-thinking.gif": -6,
        // The lightbulb above Clawd's head gets clipped at the imageView's top
        // — same pattern. Used for the asking state.
        "clawd-notification.gif": -6,
    ]

    /// Read by TouchBarController each walk-timer tick to apply per-sprite Y offset.
    /// Updated whenever set(state:tool:) picks a new sprite.
    private(set) var currentYOffset: CGFloat = 0

    init(imageView: NSImageView) {
        self.imageView = imageView
        imageView.wantsLayer = true  // required for CATransition
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.imageAlignment = .alignCenter
        imageView.animates = true     // play multi-frame GIF reps
        imageView.canDrawSubviewsIntoLayer = true
        // With wantsLayer = true, NSImageView draws via its CALayer. The layer's
        // contentsGravity overrides imageAlignment unless we set it explicitly.
        // .resizeAspect scales the contents to fit the layer bounds while
        // preserving aspect ratio, and centers them — which is what we want for
        // sprites of varying aspect ratios.
        imageView.layer?.contentsGravity = .resizeAspect
        loadPools()
    }

    /// Swap the displayed sprite to a sprite picked for (state, tool). Cross-fades
    /// unless `animated == false` or this is the first set call.
    ///
    /// Pick order (v2):
    ///   1. Tool-specific override (only when state == .working)
    ///   2. State-level override (e.g., .awaiting → idle/clawd-bubble.gif)
    ///   3. Round-robin in the per-state pool (v1 behavior, default)
    func set(state: ClawdState, tool: String? = nil, animated: Bool = true) {
        guard let url = pickURL(state: state, tool: tool) else {
            FileHandle.standardError.write(Data(
                "clawd-touchbar: no sprites in pool for state \(state.rawValue)\n".utf8
            ))
            return
        }

        // v2.4: per-sprite Y offset — updated before the image is set so the
        // walk timer's next tick (within ~30ms) picks up the new offset.
        currentYOffset = Self.spriteYOffsets[url.lastPathComponent] ?? 0

        guard let img = image(at: url) else { return }

        if animated, currentState != nil {
            let transition = CATransition()
            transition.type = .fade
            transition.duration = fadeDuration
            transition.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            imageView.layer?.add(transition, forKey: kCATransition)
        }

        imageView.image = img
        currentState = state
    }

    private func pickURL(state: ClawdState, tool: String?) -> URL? {
        // 1. Tool override (only meaningful during .working).
        if state == .working, let tool, let path = Self.toolSpriteOverrides[tool] {
            FileHandle.standardOutput.write(Data(
                "clawd-touchbar: sprite -> \(path) (tool=\(tool))\n".utf8
            ))
            return bundledURL(forSpritePath: path)
        }
        // 2. State override (e.g., .awaiting points to an idle pool sprite).
        if let path = Self.stateSpriteOverrides[state] {
            FileHandle.standardOutput.write(Data(
                "clawd-touchbar: sprite -> \(path) (state=\(state.rawValue) override)\n".utf8
            ))
            return bundledURL(forSpritePath: path)
        }
        // 3. Round-robin in the per-state pool.
        guard let pool = pools[state], !pool.isEmpty else { return nil }
        let cursor = poolCursors[state] ?? 0
        poolCursors[state] = (cursor + 1) % pool.count
        let picked = pool[cursor]
        FileHandle.standardOutput.write(Data(
            "clawd-touchbar: sprite -> \(state.rawValue)/\(picked.lastPathComponent) (pool[\(cursor)/\(pool.count - 1)])\n".utf8
        ))
        return picked
    }

    /// Resolve a "<state>/<filename>.gif" path inside the bundle's sprites/ tree.
    private func bundledURL(forSpritePath path: String) -> URL? {
        let parts = path.split(separator: "/", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return nil }
        let subdir = "sprites/\(parts[0])"
        let filename = (parts[1] as NSString).deletingPathExtension
        let ext = (parts[1] as NSString).pathExtension
        return Bundle.main.url(forResource: filename, withExtension: ext, subdirectory: subdir)
    }

    private func image(at url: URL) -> NSImage? {
        if let cached = imageCache[url] { return cached }
        let img = NSImage(contentsOf: url)
        if let img = img { imageCache[url] = img }
        return img
    }

    /// Walks the bundle's sprites/ subdirectories and builds the state → URL list mapping.
    /// States covered by `stateSpriteOverrides` are intentionally skipped — they're
    /// served by the override map, not a per-state pool. Missing directories for
    /// non-override states are warnings; the state will log when set(state:) is called.
    private func loadPools() {
        for state in ClawdState.allCases where Self.stateSpriteOverrides[state] == nil {
            let subdir = "sprites/\(state.rawValue)"
            guard let urls = Bundle.main.urls(forResourcesWithExtension: "gif", subdirectory: subdir) else {
                FileHandle.standardError.write(Data(
                    "clawd-touchbar: missing bundle subdir \(subdir)\n".utf8
                ))
                continue
            }
            pools[state] = urls.sorted { $0.lastPathComponent < $1.lastPathComponent }
        }
        let total = pools.values.map(\.count).reduce(0, +)
        let overrideCount = Self.stateSpriteOverrides.count
        FileHandle.standardOutput.write(Data(
            "clawd-touchbar: loaded \(total) sprites across \(pools.count) state pools + \(overrideCount) override states\n".utf8
        ))
    }
}
