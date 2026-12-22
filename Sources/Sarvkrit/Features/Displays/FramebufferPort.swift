import Foundation
import IOKit
import IOKit.graphics
import IOKit.i2c

/// A monitor on an Intel Mac, reached through the I²C interface on its framebuffer.
///
/// Public API, unlike its Apple silicon counterpart.
final class FramebufferPort: MonitorPort {
    let identity: MonitorIdentity
    private let framebuffer: io_service_t

    /// Takes its own reference, so the caller releases its own as usual.
    private init(identity: MonitorIdentity, framebuffer: io_service_t) {
        self.identity = identity
        self.framebuffer = framebuffer
        IOObjectRetain(framebuffer)
    }

    deinit {
        IOObjectRelease(framebuffer)
    }

    // MARK: - Talking

    func send(_ frame: [UInt8]) -> Bool {
        transact(frame, replyLength: 0) != nil
    }

    func exchange(_ frame: [UInt8], replyLength: Int) -> [UInt8]? {
        transact(frame, replyLength: replyLength)
    }

    /// One request, on the first bus that accepts it. An empty array is a send that worked.
    private func transact(_ frame: [UInt8], replyLength: Int) -> [UInt8]? {
        var busCount: IOItemCount = 0
        guard IOFBGetI2CInterfaceCount(framebuffer, &busCount) == KERN_SUCCESS else { return nil }

        for bus in 0..<busCount {
            var interface: io_service_t = 0
            guard IOFBCopyI2CInterfaceForBus(
                framebuffer, IOOptionBits(bus), &interface) == KERN_SUCCESS else { continue }
            defer { IOObjectRelease(interface) }

            // Which kind of reply to ask for is the graphics driver's business, and it says. Asking
            // for one it does not list is reported to be able to bring the driver down.
            var replyType = IOOptionBits(kIOI2CNoTransactionType)
            if replyLength > 0 {
                guard let supported = Self.replyType(of: interface) else { continue }
                replyType = supported
            }

            var connection: IOI2CConnectRef?
            guard IOI2CInterfaceOpen(interface, IOOptionBits(), &connection) == KERN_SUCCESS
            else { continue }
            defer { IOI2CInterfaceClose(connection, IOOptionBits()) }

            if let reply = Self.request(
                frame, replyLength: replyLength, replyType: replyType, on: connection) {
                return reply
            }
        }
        return nil
    }

    private static func request(_ frame: [UInt8], replyLength: Int, replyType: IOOptionBits,
                                on connection: IOI2CConnectRef?) -> [UInt8]? {
        var outgoing = frame
        // Never empty: a zero-length array has no address to give the driver.
        var incoming = [UInt8](repeating: 0, count: max(1, replyLength))
        let succeeded = outgoing.withUnsafeMutableBytes { out -> Bool in
            incoming.withUnsafeMutableBytes { back -> Bool in
                var request = IOI2CRequest()
                request.commFlags = 0
                request.sendAddress = UInt32(DDCMessage.monitorAddress)
                request.sendTransactionType = IOOptionBits(kIOI2CSimpleTransactionType)
                request.sendBuffer = vm_address_t(bitPattern: out.baseAddress)
                request.sendBytes = UInt32(out.count)
                request.replyTransactionType = replyType
                if replyLength > 0 {
                    request.replyAddress = UInt32(DDCMessage.monitorAddress | 1)
                    request.replySubAddress = DDCMessage.hostAddress
                    request.replyBuffer = vm_address_t(bitPattern: back.baseAddress)
                    request.replyBytes = UInt32(replyLength)
                    // In mach absolute time, which on Intel is nanoseconds.
                    request.minReplyDelay = UInt64(
                        MonitorConversation.gap * Double(NSEC_PER_SEC))
                }
                return IOI2CSendRequest(connection, IOOptionBits(), &request) == KERN_SUCCESS
                    && request.result == KERN_SUCCESS
            }
        }
        guard succeeded else { return nil }
        return replyLength > 0 ? incoming : []
    }

    private static func replyType(of interface: io_service_t) -> IOOptionBits? {
        guard let types = (IORegistryEntryCreateCFProperty(
            interface, kIOI2CTransactionTypesKey as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? NSNumber)?.uint64Value else { return nil }
        for type in [kIOI2CDDCciReplyTransactionType, kIOI2CSimpleTransactionType]
        where types & (UInt64(1) << UInt64(type)) != 0 {
            return IOOptionBits(type)
        }
        return nil
    }

    // MARK: - Finding them

    /// Every framebuffer with an I²C bus and a display on it. Empty on Apple silicon, which has no
    /// `IOFramebuffer` at all.
    static func all() -> [MonitorPort] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(
            kIOMainPortDefault, IOServiceMatching("IOFramebuffer"), &iterator) == KERN_SUCCESS
        else { return [] }
        defer { IOObjectRelease(iterator) }

        var found: [MonitorPort] = []
        while true {
            let framebuffer = IOIteratorNext(iterator)
            guard framebuffer != 0 else { break }
            defer { IOObjectRelease(framebuffer) }

            var busCount: IOItemCount = 0
            guard IOFBGetI2CInterfaceCount(framebuffer, &busCount) == KERN_SUCCESS, busCount > 0,
                  let identity = Self.identity(on: framebuffer) else { continue }
            found.append(FramebufferPort(identity: identity, framebuffer: framebuffer))
        }
        return found
    }

    private static func identity(on framebuffer: io_service_t) -> MonitorIdentity? {
        let info = IODisplayCreateInfoDictionary(
            framebuffer, IOOptionBits(kIODisplayOnlyPreferredName))
            .takeRetainedValue() as NSDictionary
        func number(_ key: String) -> UInt32? {
            (info[key] as? NSNumber)?.uint32Value
        }
        // No maker means nothing is plugged into this one.
        guard let vendor = number(kDisplayVendorID), let model = number(kDisplayProductID)
        else { return nil }
        return MonitorIdentity(vendor: vendor, model: model,
                               serial: number(kDisplaySerialNumber) ?? 0)
    }
}
