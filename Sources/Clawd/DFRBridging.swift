import AppKit
import ObjectiveC

// Bridges to Apple's private DFRFoundation framework
// (/System/Library/PrivateFrameworks/DFRFoundation.framework). No public API exists for
// always-on Control Strip presence; ad-hoc-signed apps don't have hardened runtime, so
// library validation never blocks the load. Verified on macOS Tahoe via the U0 smoke test.

@_silgen_name("DFRElementSetControlStripPresenceForIdentifier")
func DFRElementSetControlStripPresenceForIdentifier(_ identifier: NSString, _ visible: Bool)

@_silgen_name("DFRSystemModalShowsCloseBoxWhenFrontMost")
func DFRSystemModalShowsCloseBoxWhenFrontMost(_ show: Bool)

// `+[NSTouchBarItem addSystemTrayItem:]` and its counterpart aren't declared in public
// AppKit headers, but they live on the class. Resolve via the Obj-C runtime.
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
