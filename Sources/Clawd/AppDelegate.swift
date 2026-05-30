import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var demoTimer: Timer?
    private var demoIndex = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard HardwareDetection.touchBarPresent() else {
            FileHandle.standardError.write(Data(
                "clawd-touchbar: no Touch Bar detected on this Mac. Exiting cleanly.\n".utf8
            ))
            NSApp.terminate(nil)
            return
        }

        FileHandle.standardOutput.write(Data(
            "clawd-touchbar: Touch Bar detected. Installing modal stage + Control Strip anchor.\n".utf8
        ))

        TouchBarController.shared.install()

        FileHandle.standardOutput.write(Data(
            "clawd-touchbar: Clawd is on the wide Touch Bar stage and walking. Idle state shown.\n".utf8
        ))

        // Wire the hook listener: map each incoming event to a state. U5 will
        // replace this minimal direct mapping with a proper state machine that
        // handles timing (waking → idle after 2s, happy/error → idle after 3s,
        // Stop-without-PostToolUse → error briefly → sleeping, etc.).
        HookListener.shared.onEvent = { event in
            FileHandle.standardOutput.write(Data("clawd-touchbar: hook -> \(event.name)\n".utf8))
            switch event {
            case .sessionStart:     TouchBarController.shared.set(state: .waking)
            case .userPromptSubmit: TouchBarController.shared.set(state: .thinking)
            case .preToolUse:       TouchBarController.shared.set(state: .working)
            case .postToolUse:      TouchBarController.shared.set(state: .happy)
            case .notification(let n) where n.notificationType == "permission_prompt":
                TouchBarController.shared.set(state: .notification)
            case .notification:     break
            case .stop:             TouchBarController.shared.set(state: .sleeping)
            case .unknown:          break
            }
        }
        HookListener.shared.start()

        // Demo cycle for visual verification + README GIF recording (U7).
        // Set CLAWD_DEMO_CYCLE=1 to cycle through all 8 states every 2 seconds.
        if ProcessInfo.processInfo.environment["CLAWD_DEMO_CYCLE"] != nil {
            startDemoCycle()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        demoTimer?.invalidate()
        demoTimer = nil
        HookListener.shared.stop()
        TouchBarController.shared.cleanup()
        FileHandle.standardOutput.write(Data("clawd-touchbar: shutting down.\n".utf8))
    }

    private func startDemoCycle() {
        FileHandle.standardOutput.write(Data(
            "clawd-touchbar: CLAWD_DEMO_CYCLE set — cycling all 8 states every 2s.\n".utf8
        ))
        let timer = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            self.demoIndex = (self.demoIndex + 1) % ClawdState.allCases.count
            let state = ClawdState.allCases[self.demoIndex]
            TouchBarController.shared.set(state: state)
            FileHandle.standardOutput.write(Data(
                "clawd-touchbar: demo -> \(state.rawValue)\n".utf8
            ))
        }
        RunLoop.main.add(timer, forMode: .common)
        demoTimer = timer
    }
}
