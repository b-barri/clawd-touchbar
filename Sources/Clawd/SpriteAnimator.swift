import AppKit
import QuartzCore

final class SpriteAnimator {
    private let imageView: NSImageView
    private var cache: [ClawdState: NSImage] = [:]
    private var currentState: ClawdState?

    /// Cross-fade duration between states. ~150ms reads as "alive but not jarring" at 30pt.
    private let fadeDuration: CFTimeInterval = 0.15

    init(imageView: NSImageView) {
        self.imageView = imageView
        imageView.wantsLayer = true  // required for CATransition
        imageView.imageScaling = .scaleProportionallyDown
        imageView.animates = true     // play multi-frame GIF reps
        imageView.canDrawSubviewsIntoLayer = true
    }

    /// Swap the displayed sprite to `state`. Cross-fades unless `animated == false`
    /// or this is the first set (no previous image to fade from).
    func set(state: ClawdState, animated: Bool = true) {
        guard state != currentState else { return }
        let newImage = image(for: state)

        if animated, currentState != nil {
            let transition = CATransition()
            transition.type = .fade
            transition.duration = fadeDuration
            transition.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            imageView.layer?.add(transition, forKey: kCATransition)
        }

        imageView.image = newImage
        currentState = state
    }

    private func image(for state: ClawdState) -> NSImage? {
        if let cached = cache[state] { return cached }
        guard let url = Bundle.main.url(forResource: state.rawValue, withExtension: "gif") else {
            FileHandle.standardError.write(Data(
                "clawd-touchbar: missing sprite \(state.rawValue).gif in bundle Resources\n".utf8
            ))
            return nil
        }
        let img = NSImage(contentsOf: url)
        cache[state] = img
        return img
    }
}
