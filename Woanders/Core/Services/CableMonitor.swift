import Foundation
import IOKit
import IOKit.usb

protocol CableMonitor: Sendable {
    func isIPhoneAttached() -> Bool
    /// Yields whenever a USB device is plugged in or pulled.
    func changes() -> AsyncStream<Void>
}

/// Asks the USB registry directly. It knows about a pulled cable at once, `devicectl` can lag behind.
struct USBCableMonitor: CableMonitor {
    private static let deviceClass = "IOUSBHostDevice"
    private static let appleVendorID = 0x05AC

    func isIPhoneAttached() -> Bool {
        var iterator: io_iterator_t = 0
        let matching = IOServiceMatching(Self.deviceClass)
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else { return false }
        defer { IOObjectRelease(iterator) }
        var found = false
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            func property(_ key: String) -> Any? {
                IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
            }
            if property("idVendor") as? Int == Self.appleVendorID,
               (property("USB Product Name") as? String)?.localizedCaseInsensitiveContains("iPhone") == true {
                found = true
            }
        }
        return found
    }

    func changes() -> AsyncStream<Void> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let subscription = Subscription(deviceClass: Self.deviceClass) { continuation.yield() }
            continuation.onTermination = { _ in subscription.cancel() }
        }
    }

    /// Owns the IOKit notifications. All access after init happens on `queue`.
    private final class Subscription: @unchecked Sendable {
        private let queue = DispatchQueue(label: "com.iamginsley.woanders.usb")
        private let port = IONotificationPortCreate(kIOMainPortDefault)
        private var iterators: [io_iterator_t] = []
        private let onChange: @Sendable () -> Void

        init(deviceClass: String, onChange: @escaping @Sendable () -> Void) {
            self.onChange = onChange
            IONotificationPortSetDispatchQueue(port, queue)
            queue.sync {
                for event in [kIOFirstMatchNotification, kIOTerminatedNotification] {
                    var iterator: io_iterator_t = 0
                    let callback: IOServiceMatchingCallback = { context, iterator in
                        Subscription.drain(iterator)
                        guard let context else { return }
                        Unmanaged<Subscription>.fromOpaque(context).takeUnretainedValue().onChange()
                    }
                    let result = IOServiceAddMatchingNotification(
                        port, event, IOServiceMatching(deviceClass), callback,
                        Unmanaged.passUnretained(self).toOpaque(), &iterator)
                    guard result == KERN_SUCCESS else { continue }
                    // Notifications only start once the iterator has been emptied.
                    Self.drain(iterator)
                    iterators.append(iterator)
                }
            }
        }

        func cancel() {
            queue.async { [self] in
                iterators.forEach { IOObjectRelease($0) }
                iterators = []
                IONotificationPortDestroy(port)
            }
        }

        private static func drain(_ iterator: io_iterator_t) {
            while case let service = IOIteratorNext(iterator), service != 0 { IOObjectRelease(service) }
        }
    }
}
