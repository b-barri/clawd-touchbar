import AppKit
import ObjectiveC

// Bridges to Apple's private DFRFoundation framework
// (/System/Library/PrivateFrameworks/DFRFoundation.framework). No public API exists for
// always-on Control Strip presence or modal Touch Bar takeover; ad-hoc-signed apps
// don't have hardened runtime, so library validation never blocks the load.
// Verified on macOS Tahoe via the U0 + modal smoke tests.

@_silgen_name("DFRElementSetControlStripPresenceForIdentifier")
func DFRElementSetControlStripPresenceForIdentifier(_ identifier: NSString, _ visible: Bool)

@_silgen_name("DFRSystemModalShowsCloseBoxWhenFrontMost")
func DFRSystemModalShowsCloseBoxWhenFrontMost(_ show: Bool)

// `+[NSTouchBarItem addSystemTrayItem:]` and counterpart aren't in public AppKit
// headers but live on the class. Resolve via Obj-C runtime.
enum NSTouchBarItemPrivate {
    static func addSystemTrayItem(_ item: NSTouchBarItem) {
        callClassMethod(named: "addSystemTrayItem:", with: item)
    }

    static func removeSystemTrayItem(_ item: NSTouchBarItem) {
        callClassMethod(named: "removeSystemTrayItem:", with: item)
    }

    private static func callClassMethod(named selectorName: String, with item: NSTouchBarItem) {
        let cls: AnyClass = NSTouchBarItem.self
        let sel = NSSelectorFromString(selectorName)
        guard let method = class_getClassMethod(cls, sel) else {
            FileHandle.standardError.write(Data(
                "clawd-touchbar: NSTouchBarItem.\(selectorName) not found via Obj-C runtime\n".utf8
            ))
            return
        }
        typealias Func = @convention(c) (AnyClass, Selector, NSTouchBarItem) -> Void
        let imp = method_getImplementation(method)
        let function = unsafeBitCast(imp, to: Func.self)
        function(cls, sel, item)
    }
}

// `+[NSTouchBar presentSystemModalTouchBar:placement:systemTrayItemIdentifier:]` is
// the private class method that overrides the focused app's Touch Bar with ours.
// The companion `dismissSystem...` reverses it. Smoke test on 2026-05-31 confirmed
// the `TouchBar` variant works on macOS Tahoe (the `FunctionBar` variant is also
// present in Avery's binary but didn't resolve here; we try `TouchBar` first).
enum NSTouchBarPrivate {
    static func presentSystemModal(touchBar: NSTouchBar, placement: Int, systemTrayItemIdentifier: NSTouchBarItem.Identifier) {
        let cls: AnyClass = NSTouchBar.self
        let candidates = [
            "presentSystemModalTouchBar:placement:systemTrayItemIdentifier:",
            "presentSystemModalFunctionBar:placement:systemTrayItemIdentifier:",
        ]
        typealias PresentFunc = @convention(c) (AnyClass, Selector, NSTouchBar, Int, NSString) -> Void
        for name in candidates {
            let sel = NSSelectorFromString(name)
            if let method = class_getClassMethod(cls, sel) {
                let function = unsafeBitCast(method_getImplementation(method), to: PresentFunc.self)
                function(cls, sel, touchBar, placement, systemTrayItemIdentifier.rawValue as NSString)
                return
            }
        }
        FileHandle.standardError.write(Data(
            "clawd-touchbar: no modal-present selector found on NSTouchBar — modal takeover unavailable\n".utf8
        ))
    }

    static func dismissSystemModal(touchBar: NSTouchBar) {
        let cls: AnyClass = NSTouchBar.self
        let candidates = [
            "dismissSystemModalTouchBar:",
            "dismissSystemModalFunctionBar:",
        ]
        typealias DismissFunc = @convention(c) (AnyClass, Selector, NSTouchBar) -> Void
        for name in candidates {
            let sel = NSSelectorFromString(name)
            if let method = class_getClassMethod(cls, sel) {
                let function = unsafeBitCast(method_getImplementation(method), to: DismissFunc.self)
                function(cls, sel, touchBar)
                return
            }
        }
    }
}
