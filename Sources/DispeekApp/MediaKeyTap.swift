import AppKit
import ApplicationServices
import DispeekCore

// Brightness keys through a session event tap on system-defined events. Needs Accessibility permission.
@MainActor
final class MediaKeyTap {
    typealias Press = (key: MediaKey, fine: Bool, display: CGDirectDisplayID)

    private let route: @MainActor () -> KeyTarget
    private let handle: @MainActor (Press) -> Void
    private let lost: @MainActor () -> Void
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    // Up keys whose key-down was swallowed, so their key-up is too.
    private var held: Set<Bool> = []

    // `lost` runs once the permission is gone; the tap is already stopped then.
    init(route: @escaping @MainActor () -> KeyTarget, handle: @escaping @MainActor (Press) -> Void,
         lost: @escaping @MainActor () -> Void = {}) {
        self.route = route
        self.handle = handle
        self.lost = lost
    }

    // Stop is main-actor isolated, so this only releases what start() added.
    isolated deinit { stop() }

    static func isTrusted(prompt: Bool) -> Bool {
        guard prompt else { return AXIsProcessTrusted() }
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    static func mediaKey(_ event: NSEvent) -> MediaKey? {
        guard event.type == .systemDefined, event.subtype.rawValue == 8 else { return nil }
        return MediaKey(data1: event.data1)
    }

    // True swallows the event. The work happens a turn later, so the tap never waits for it.
    func filter(_ event: NSEvent) -> Bool {
        guard let key = Self.mediaKey(event) else { return false }
        guard key.down else { return held.remove(key.up) != nil }
        guard case .external(let id) = route() else {
            held.remove(key.up)
            return false
        }
        held.insert(key.up)
        let press = (key, event.modifierFlags.contains([.option, .shift]), id)
        DispatchQueue.main.async { [weak self] in self?.handle(press) }
        return true
    }

    // False if macOS refused the tap.
    func start() -> Bool {
        guard tap == nil else { return true }
        let mask = CGEventMask(1 << NSEvent.EventType.systemDefined.rawValue)
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                          eventsOfInterest: mask, callback: { _, type, event, info in
            guard let info else { return Unmanaged.passUnretained(event) }
            let owner = Unmanaged<MediaKeyTap>.fromOpaque(info).takeUnretainedValue()
            // Added to the main run loop.
            let swallow = MainActor.assumeIsolated { owner.swallows(type, event) }
            return swallow ? nil : Unmanaged.passUnretained(event)
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        self.tap = tap
        self.source = source
        return true
    }

    func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        tap = nil
        source = nil
        held = []
    }

    private func swallows(_ type: CGEventType, _ event: CGEvent) -> Bool {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            guard AXIsProcessTrusted() else { return dropLater() }
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        default:
            guard let ns = NSEvent(cgEvent: event), Self.mediaKey(ns) != nil else { return false }
            // Without the permission nothing may be swallowed: the keys go back to macOS.
            guard AXIsProcessTrusted() else { return dropLater() }
            return filter(ns)
        }
    }

    // Not inside the tap's own callback. Always false: nothing is swallowed.
    private func dropLater() -> Bool {
        DispatchQueue.main.async { [weak self] in
            guard let self, tap != nil else { return }
            stop()
            lost()
        }
        return false
    }
}
