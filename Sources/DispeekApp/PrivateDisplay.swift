import CoreGraphics
import DispeekCore
import Foundation
import IOKit

enum PrivateDisplay {
    private typealias CreateService = @Sendable @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    private typealias I2C = @Sendable @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn
    private typealias CreateInfo = @Sendable @convention(c) (CGDirectDisplayID) -> Unmanaged<CFDictionary>?
    private typealias GetBrightness = @Sendable @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetBrightness = @Sendable @convention(c) (CGDirectDisplayID, Float) -> Int32

    private static let ioKit = "/System/Library/Frameworks/IOKit.framework/IOKit"
    private static let coreDisplay = "/System/Library/Frameworks/CoreDisplay.framework/CoreDisplay"
    private static let displayServices = "/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices"

    private static let createService: CreateService? = symbol("IOAVServiceCreateWithService", in: ioKit)
    private static let i2cRead: I2C? = symbol("IOAVServiceReadI2C", in: ioKit)
    private static let i2cWrite: I2C? = symbol("IOAVServiceWriteI2C", in: ioKit)
    private static let createInfo: CreateInfo? = symbol("CoreDisplay_DisplayCreateInfoDictionary", in: coreDisplay)
    private static let getBrightness: GetBrightness? = symbol("DisplayServicesGetBrightness", in: displayServices)
    private static let setBrightness: SetBrightness? = symbol("DisplayServicesSetBrightness", in: displayServices)

    private static func symbol<T>(_ name: String, in library: String) -> T? {
        guard let handle = dlopen(library, RTLD_NOW), let address = dlsym(handle, name) else { return nil }
        return unsafeBitCast(address, to: T.self)
    }

    // MARK: DDC services

    static func avServices() -> [(service: CFTypeRef, candidate: ServiceCandidate)] {
        guard let createService else { return [] }
        let root = IORegistryGetRootEntry(kIOMainPortDefault)
        defer { IOObjectRelease(root) }
        var iterator = io_iterator_t()
        guard IORegistryEntryCreateIterator(root, kIOServicePlane,
                                            IOOptionBits(kIORegistryIterateRecursively), &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        // The registry can change during the walk, which ends it early.
        for _ in 0..<3 {
            var found: [(service: CFTypeRef, candidate: ServiceCandidate)] = []
            var framebuffer: ServiceCandidate?
            while case let entry = IOIteratorNext(iterator), entry != 0 {
                defer { IOObjectRelease(entry) }
                switch name(of: entry) {
                case "AppleCLCD2", "IOMobileFramebufferShim":
                    framebuffer = candidate(entry)
                case "DCPAVServiceProxy":
                    // A framebuffer is followed by its own proxy.
                    defer { framebuffer = nil }
                    guard property("Location", of: entry) as? String == "External",
                          let service = createService(kCFAllocatorDefault, entry)?.takeRetainedValue() else { continue }
                    found.append((service, framebuffer ?? ServiceCandidate(vendor: 0, product: 0, serial: 0, name: nil, location: nil)))
                default:
                    break
                }
            }
            if IOIteratorIsValid(iterator) != 0 { return found }
            IOIteratorReset(iterator)
        }
        return []
    }

    static func info(of id: CGDirectDisplayID) -> DisplayInfo? {
        guard CGDisplayIsOnline(id) != 0 else { return nil }
        let info = createInfo?(id)?.takeRetainedValue() as? [String: Any]
        let names = info?["DisplayProductName"] as? [String: String]
        return DisplayInfo(id: id, vendor: CGDisplayVendorNumber(id), product: CGDisplayModelNumber(id),
                           serial: CGDisplaySerialNumber(id), name: names?["en_US"] ?? names?.values.first,
                           location: info?["IODisplayLocation"] as? String)
    }

    static func readI2C(_ service: CFTypeRef, _ bytes: inout [UInt8]) -> Bool {
        i2cRead?(service, 0x37, 0x51, &bytes, UInt32(bytes.count)) == kIOReturnSuccess
    }

    static func writeI2C(_ service: CFTypeRef, _ bytes: [UInt8]) -> Bool {
        var bytes = bytes
        return i2cWrite?(service, 0x37, 0x51, &bytes, UInt32(bytes.count)) == kIOReturnSuccess
    }

    private static func candidate(_ framebuffer: io_registry_entry_t) -> ServiceCandidate {
        let attributes = property("DisplayAttributes", of: framebuffer) as? [String: Any]
        let product = attributes?["ProductAttributes"] as? [String: Any]
        func number(_ key: String) -> UInt32 { (product?[key] as? NSNumber)?.uint32Value ?? 0 }
        return ServiceCandidate(vendor: number("LegacyManufacturerID"), product: number("ProductID"), serial: number("SerialNumber"),
                                name: product?["ProductName"] as? String,
                                location: IORegistryEntryCopyPath(framebuffer, kIOServicePlane)?.takeRetainedValue() as String?)
    }

    private static func name(of entry: io_registry_entry_t) -> String {
        var name = [CChar](repeating: 0, count: MemoryLayout<io_name_t>.size)
        guard IORegistryEntryGetName(entry, &name) == KERN_SUCCESS else { return "" }
        return name.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
    }

    private static func property(_ key: String, of entry: io_registry_entry_t) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
    }

    // MARK: Built-in display

    static func builtInBrightness(_ id: CGDirectDisplayID) -> Float? {
        var value: Float = -1
        guard CGDisplayIsBuiltin(id) != 0, getBrightness?(id, &value) == 0, (0...1).contains(value) else { return nil }
        return value
    }

    static func setBuiltInBrightness(_ id: CGDirectDisplayID, _ value: Float) -> Bool {
        guard CGDisplayIsBuiltin(id) != 0, value.isFinite else { return false }
        return setBrightness?(id, min(max(value, 0), 1)) == 0
    }
}
