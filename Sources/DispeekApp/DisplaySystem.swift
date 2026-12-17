import AppKit
import CoreGraphics
import DispeekCore

struct ExternalDisplay: Identifiable, Equatable {
    let id: CGDirectDisplayID
    let key: DisplayKey
    let name: String
}

enum DisplayError: Error, Equatable {
    case builtIn
    case mirrored
    case modeNotFound
    case configurationFailed(Int32)

    func message(for display: ExternalDisplay) -> String {
        switch self {
        case .builtIn: "The built-in display can't be changed."
        case .mirrored: "\(display.name) is mirrored, and changing it would change the built-in display too. Turn off mirroring in System Settings → Displays first."
        case .modeNotFound: "\(display.name) no longer offers that mode."
        case .configurationFailed(let code): "macOS refused the change (error \(code))."
        }
    }
}

@MainActor
enum DisplaySystem {
    nonisolated static func externalIDs() -> [CGDirectDisplayID] {
        onlineIDs().filter { CGDisplayIsBuiltin($0) == 0 }
    }

    static func builtInID() -> CGDirectDisplayID? {
        onlineIDs().first { CGDisplayIsBuiltin($0) == 1 }
    }

    private nonisolated static func onlineIDs() -> [CGDirectDisplayID] {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return [] }
        return Array(ids.prefix(Int(count)))
    }

    static func externalDisplays() -> [ExternalDisplay] {
        externalIDs().map { id in
            ExternalDisplay(
                id: id,
                key: DisplayKey(vendor: CGDisplayVendorNumber(id), model: CGDisplayModelNumber(id),
                                serial: CGDisplaySerialNumber(id)),
                name: name(of: id))
        }
    }

    static func catalog(for id: CGDirectDisplayID) -> ModeCatalog {
        let modes = allModes(of: id).map(info)
        return ModeCatalog(modes: modes, currentID: CGDisplayCopyDisplayMode(id).map { $0.ioDisplayModeID })
    }

    static func apply(_ mode: DisplayModeInfo, to id: CGDirectDisplayID) throws(DisplayError) {
        guard CGDisplayIsBuiltin(id) == 0 else { throw .builtIn }
        guard CGDisplayIsInMirrorSet(id) == 0 else { throw .mirrored }
        guard mode.usableForDesktopGUI else { throw .modeNotFound }
        let candidates = allModes(of: id).filter { $0.isUsableForDesktopGUI() && info($0).choice == mode.choice }
        guard let target = candidates.first(where: { $0.ioDisplayModeID == mode.id }) ?? candidates.first else {
            throw .modeNotFound
        }
        var config: CGDisplayConfigRef?
        var error = CGBeginDisplayConfiguration(&config)
        guard error == .success, let config else { throw .configurationFailed(error.rawValue) }
        error = CGConfigureDisplayWithDisplayMode(config, id, target, nil)
        guard error == .success else {
            CGCancelDisplayConfiguration(config)
            throw .configurationFailed(error.rawValue)
        }
        error = CGCompleteDisplayConfiguration(config, .permanently)
        guard error == .success else { throw .configurationFailed(error.rawValue) }
    }

    static func gammaTable(of id: CGDirectDisplayID) -> GammaTable? {
        var count = CGDisplayGammaTableCapacity(id)
        guard count > 0 else { return nil }
        var red = [CGGammaValue](repeating: 0, count: Int(count)), green = red, blue = red
        guard CGGetDisplayTransferByTable(id, count, &red, &green, &blue, &count) == .success, count > 0 else { return nil }
        return GammaTable(red: Array(red.prefix(Int(count))), green: Array(green.prefix(Int(count))), blue: Array(blue.prefix(Int(count))))
    }

    static func setGammaTable(_ table: GammaTable, of id: CGDirectDisplayID) -> Bool {
        guard CGDisplayIsBuiltin(id) == 0 else { return false }
        return CGSetDisplayTransferByTable(id, UInt32(table.red.count), table.red, table.green, table.blue) == .success
    }

    static func restoreGamma() {
        CGDisplayRestoreColorSyncSettings()
    }

    static func find(_ query: String?, in displays: [ExternalDisplay]) -> ExternalDisplay? {
        guard let query else { return displays.count == 1 ? displays[0] : nil }
        guard !query.isEmpty else { return nil }
        if let number = UInt32(query), let match = displays.first(where: { $0.id == number }) { return match }
        let sameKey = displays.filter { $0.key.description == query }
        if sameKey.count == 1 { return sameKey[0] }
        let exact = displays.filter { $0.name.caseInsensitiveCompare(query) == .orderedSame }
        if exact.count == 1 { return exact[0] }
        let prefix = displays.filter { $0.name.lowercased().hasPrefix(query.lowercased()) }
        return prefix.count == 1 ? prefix[0] : nil
    }

    private static func allModes(of id: CGDirectDisplayID) -> [CGDisplayMode] {
        let options = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
        return CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode] ?? []
    }

    private static func info(_ mode: CGDisplayMode) -> DisplayModeInfo {
        DisplayModeInfo(id: mode.ioDisplayModeID, width: mode.width, height: mode.height,
                        pixelWidth: mode.pixelWidth, pixelHeight: mode.pixelHeight,
                        refreshRate: mode.refreshRate, ioFlags: mode.ioFlags,
                        usableForDesktopGUI: mode.isUsableForDesktopGUI())
    }

    static func screen(for id: CGDirectDisplayID) -> NSScreen? {
        NSScreen.screens.first { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id }
    }

    static func displayUnderPointer() -> CGDirectDisplayID? {
        guard let point = CGEvent(source: nil)?.location else { return nil }
        var id: CGDirectDisplayID = 0
        var count: UInt32 = 0
        guard CGGetDisplaysWithPoint(point, 1, &id, &count) == .success, count == 1 else { return nil }
        return id
    }

    private static func name(of id: CGDirectDisplayID) -> String {
        screen(for: id)?.localizedName ?? "Display \(id)"
    }
}
