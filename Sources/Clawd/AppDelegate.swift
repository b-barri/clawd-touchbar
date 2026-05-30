import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        guard HardwareDetection.touchBarPresent() else {
            FileHandle.standardError.write(Data(
                "clawd-touchbar: no Touch Bar detected on this Mac. Exiting cleanly.\n".utf8
            ))
            NSApp.terminate(nil)
            return
        }

        FileHandle.standardOutput.write(Data(
            "clawd-touchbar: Touch Bar detected. Installing Control Strip item.\n".utf8
        ))

        TouchBarController.shared.installControlStripItem()

        FileHandle.standardOutput.write(Data(
            "clawd-touchbar: Control Strip item installed. Look for the orange placeholder.\n".utf8
        ))
    }

    func applicationWillTerminate(_ notification: Notification) {
        TouchBarController.shared.cleanup()
        FileHandle.standardOutput.write(Data("clawd-touchbar: shutting down.\n".utf8))
    }
}
