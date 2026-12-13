// DDC/CI for external monitors on Apple Silicon: the same channel the
// monitor's own buttons use. Built from the VESA DDC/CI and MCCS public
// specifications (Set VCP 0x03, Get VCP 0x01; VCP 0x10 luminance, 0x62
// audio volume), sent over the IOAVService I2C calls in IOKit.

import CoreGraphics
import Foundation
import IOKit

enum VCP: UInt8 {
    case brightness = 0x10
    case volume = 0x62
}

final class DDC {
    static let shared = DDC()

    private typealias CreateFn = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    private typealias I2CFn = @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> Int32

    private let createFn: CreateFn?
    private let readFn: I2CFn?
    private let writeFn: I2CFn?

    private let queue = DispatchQueue(label: "trackedge.ddc")
    private var services: [CGDirectDisplayID: CFTypeRef] = [:]
    private var maxValue: [CGDirectDisplayID: [UInt8: UInt16]] = [:]
    private var cache: [CGDirectDisplayID: [UInt8: Float]] = [:]
    private var pending: [CGDirectDisplayID: [UInt8: Float]] = [:]
    private var writing = false
    private let lock = NSLock()

    private static let chip: UInt32 = 0x37       // DDC/CI I2C address
    private static let host: UInt8 = 0x51        // source address
    private static let monitorWrite: UInt8 = 0x6E

    private init() {
        let h = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_NOW)
        func sym<T>(_ n: String, _ t: T.Type) -> T? {
            guard let h, let s = dlsym(h, n) else { return nil }
            return unsafeBitCast(s, to: T.self)
        }
        createFn = sym("IOAVServiceCreateWithService", CreateFn.self)
        readFn = sym("IOAVServiceReadI2C", I2CFn.self)
        writeFn = sym("IOAVServiceWriteI2C", I2CFn.self)
        refresh()
    }

    var controllableCount: Int { lock.withLock { services.count } }

    func isControllable(_ id: CGDirectDisplayID) -> Bool { lock.withLock { services[id] != nil } }

    /// Pair each external framebuffer with the DDC service that follows it in the registry.
    func refresh() {
        guard let createFn else { return }
        var found: [(attrs: [String: Any], service: CFTypeRef)] = []
        var iterator: io_iterator_t = 0
        let root = IORegistryGetRootEntry(kIOMainPortDefault)
        guard IORegistryEntryCreateIterator(root, kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively),
                                            &iterator) == KERN_SUCCESS else { return }
        defer { IOObjectRelease(iterator) }
        var lastAttrs: [String: Any]?
        while case let entry = IOIteratorNext(iterator), entry != 0 {
            defer { IOObjectRelease(entry) }
            var nameBuf = [CChar](repeating: 0, count: 128)
            IOObjectGetClass(entry, &nameBuf)
            let cls = String(cString: nameBuf)
            if cls == "IOMobileFramebufferShim" || cls == "AppleCLCD2" {
                if let a = IORegistryEntryCreateCFProperty(entry, "DisplayAttributes" as CFString, nil, 0)?
                    .takeRetainedValue() as? [String: Any] {
                    lastAttrs = a["ProductAttributes"] as? [String: Any] ?? [:]
                }
            } else if cls == "DCPAVServiceProxy" {
                let loc = IORegistryEntryCreateCFProperty(entry, "Location" as CFString, nil, 0)?
                    .takeRetainedValue() as? String
                if loc == "External", let svc = createFn(kCFAllocatorDefault, entry)?.takeRetainedValue() {
                    found.append((lastAttrs ?? [:], svc))
                    lastAttrs = nil
                }
            }
        }

        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        CGGetOnlineDisplayList(16, &ids, &count)
        let externals = ids.prefix(Int(count)).filter { CGDisplayIsBuiltin($0) == 0 }

        var map: [CGDirectDisplayID: CFTypeRef] = [:]
        var unused = found
        for id in externals {
            let match = unused.firstIndex { f in
                let vendor = (f.attrs["LegacyManufacturerID"] as? NSNumber)?.uint32Value
                let product = (f.attrs["ProductID"] as? NSNumber)?.uint32Value
                let serial = (f.attrs["SerialNumber"] as? NSNumber)?.uint32Value
                guard vendor == CGDisplayVendorNumber(id), product == CGDisplayModelNumber(id) else { return false }
                return serial == nil || serial == 0 || serial == CGDisplaySerialNumber(id)
            }
            if let i = match { map[id] = unused.remove(at: i).service }
        }
        // One external display and one service left: they belong together.
        let unmatched = externals.filter { map[$0] == nil }
        if unmatched.count == 1, unused.count == 1 { map[unmatched[0]] = unused[0].service }

        lock.withLock {
            services = map
            cache = cache.filter { map[$0.key] != nil }
        }
    }

    // MARK: Wire protocol

    private func checksum(_ start: UInt8, _ bytes: [UInt8]) -> UInt8 { bytes.reduce(start, ^) }

    private func write(_ service: CFTypeRef, _ payload: [UInt8]) -> Bool {
        guard let writeFn else { return false }
        var packet = [UInt8(0x80 | payload.count)] + payload
        packet.append(checksum(Self.monitorWrite ^ Self.host, packet))
        var ok = false
        for _ in 0..<2 {   // monitors drop the odd packet; sending twice is harmless for Set VCP
            ok = packet.withUnsafeMutableBytes {
                writeFn(service, Self.chip, UInt32(Self.host), $0.baseAddress!, UInt32($0.count))
            } == 0 || ok
            usleep(10_000)
        }
        return ok
    }

    /// Get VCP: returns (current, max).
    private func read(_ service: CFTypeRef, _ code: UInt8) -> (UInt16, UInt16)? {
        guard let readFn, let writeFn else { return nil }
        for _ in 0..<4 {
            var packet: [UInt8] = [0x82, 0x01, code]
            packet.append(checksum(Self.monitorWrite ^ Self.host, packet))
            let w = packet.withUnsafeMutableBytes {
                writeFn(service, Self.chip, UInt32(Self.host), $0.baseAddress!, UInt32($0.count))
            }
            guard w == 0 else { usleep(30_000); continue }
            usleep(50_000)
            var reply = [UInt8](repeating: 0, count: 12)
            let r = reply.withUnsafeMutableBytes { readFn(service, Self.chip, 0, $0.baseAddress!, 12) }
            // reply: 6E 88 02 result code type maxH maxL curH curL checksum
            if r == 0, reply[2] == 0x02, reply[3] == 0x00, reply[4] == code {
                let maxV = UInt16(reply[6]) << 8 | UInt16(reply[7])
                let cur = UInt16(reply[8]) << 8 | UInt16(reply[9])
                if maxV > 0 { return (cur, maxV) }
            }
            usleep(40_000)
        }
        return nil
    }

    // MARK: Public

    func cachedOrRead(_ id: CGDirectDisplayID, _ code: VCP) -> Float? {
        if let v = lock.withLock({ cache[id]?[code.rawValue] }) { return v }
        guard let service = lock.withLock({ services[id] }) else { return nil }
        guard let (cur, maxV) = queue.sync(execute: { read(service, code.rawValue) }) else { return nil }
        let v = Float(cur) / Float(maxV)
        lock.withLock {
            maxValue[id, default: [:]][code.rawValue] = maxV
            cache[id, default: [:]][code.rawValue] = v
        }
        return v
    }

    /// Coalesces fast slides: only the newest value per display is sent.
    func set(_ id: CGDirectDisplayID, _ code: VCP, _ value: Float) -> Bool {
        let v = min(max(value, 0), 1)
        let startWriter: Bool = lock.withLock {
            guard services[id] != nil else { return false }
            cache[id, default: [:]][code.rawValue] = v
            pending[id, default: [:]][code.rawValue] = v
            if writing { return false }
            writing = true
            return true
        }
        guard isControllable(id) else { return false }
        if startWriter { queue.async { self.drain() } }
        return true
    }

    private func drain() {
        while true {
            let job: (CGDirectDisplayID, UInt8, Float, CFTypeRef, UInt16)? = lock.withLock {
                for (id, codes) in pending {
                    if let (code, v) = codes.first, let s = services[id] {
                        pending[id]?[code] = nil
                        if pending[id]?.isEmpty == true { pending[id] = nil }
                        return (id, code, v, s, maxValue[id]?[code] ?? 100)
                    }
                    pending[id] = nil
                }
                writing = false
                return nil
            }
            guard let (_, code, v, service, maxV) = job else { return }
            let raw = UInt16((v * Float(maxV)).rounded())
            _ = write(service, [0x03, code, UInt8(raw >> 8), UInt8(raw & 0xFF)])
            usleep(30_000)
        }
    }
}
