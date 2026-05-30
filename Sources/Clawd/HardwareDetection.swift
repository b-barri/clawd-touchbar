import Foundation
import IOKit
import IOKit.hid

enum HardwareDetection {
    /// Returns true if this Mac has Touch Bar hardware.
    ///
    /// The Touch Bar is exposed as an `IOHIDDevice` with `Product == "TouchBarUserDevice"` on
    /// both Intel (2016–2019) and Apple Silicon (2020 13" MBP) Touch Bar Macs. The older
    /// `AppleEmbeddedDFR` IOService class match used by Pock and MTMR returns nothing on
    /// Apple Silicon — verified empirically on a MacBookPro17,1 (M1 13" 2020).
    ///
    /// Public IOKit API; no entitlements required.
    static func touchBarPresent() -> Bool {
        guard let matching = IOServiceMatching(kIOHIDDeviceKey) as NSMutableDictionary? else {
            return false
        }
        matching[kIOHIDProductKey] = "TouchBarUserDevice"

        var iterator: io_iterator_t = 0
        let result = IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator)
        guard result == KERN_SUCCESS else { return false }
        defer { IOObjectRelease(iterator) }

        let service = IOIteratorNext(iterator)
        guard service != IO_OBJECT_NULL else { return false }
        IOObjectRelease(service)
        return true
    }
}
