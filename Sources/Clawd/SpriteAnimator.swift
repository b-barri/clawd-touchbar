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

    init(imageView: NSImageView) {
        self.imageView = imageView
        imageView.wantsLayer = true  // required for CATransition
        imageView.imageScaling = .scaleProportionallyDown
        imageView.animates = true     // play multi-frame GIF reps
        imageView.canDrawSubviewsIntoLayer = true
        loadPools()
    }

    /// Swap the displayed sprite to a GIF from `state`'s pool. Cross-fades unless
    /// `animated == false` or this is the first set call.
    func set(state: ClawdState, animated: Bool = true) {
        guard let pool = pools[state], !pool.isEmpty else {
            FileHandle.standardError.write(Data(
                "clawd-touchbar: no sprites in pool for state \(state.rawValue)\n".utf8
            ))
            return
        }

        // Round-robin within the pool. If the state hasn't changed, picking the next
        // pool member is what gives idle/thinking/working visual variety over time.
        let cursor = poolCursors[state] ?? 0
        poolCursors[state] = (cursor + 1) % pool.count
        let url = pool[cursor]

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

    private func image(at url: URL) -> NSImage? {
        if let cached = imageCache[url] { return cached }
        let img = NSImage(contentsOf: url)
        if let img = img { imageCache[url] = img }
        return img
    }

    /// Walks the bundle's sprites/ subdirectories and builds the state → URL list mapping.
    /// Missing directories are reported but don't abort startup; states without sprites
    /// will log a warning when set(state:) is called.
    private func loadPools() {
        for state in ClawdState.allCases {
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
        FileHandle.standardOutput.write(Data(
            "clawd-touchbar: loaded \(total) sprites across \(pools.count) state pools\n".utf8
        ))
    }
}
