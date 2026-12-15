import Foundation

public struct LogicalSize: Hashable, Codable, Comparable, CustomStringConvertible, Sendable {
    public let width: Int
    public let height: Int

    public init(_ width: Int, _ height: Int) {
        self.width = width
        self.height = height
    }

    public init?(parsing text: String) {
        let parts = text.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "x" || $0 == "×" })
        guard parts.count == 2, let w = Int(parts[0]), let h = Int(parts[1]), w > 0, h > 0 else { return nil }
        self.init(w, h)
    }

    func scaled(by factor: Double) -> LogicalSize {
        LogicalSize(Int((Double(width) * factor).rounded()), Int((Double(height) * factor).rounded()))
    }

    public var description: String { "\(width)×\(height)" }

    public static func < (a: LogicalSize, b: LogicalSize) -> Bool {
        (a.width, a.height) < (b.width, b.height)
    }
}

public struct RefreshRate: Hashable, Codable, Comparable, CustomStringConvertible, Sendable {
    public let centihertz: Int

    public init(hz: Double) {
        centihertz = Int((hz * 100).rounded())
    }

    public var hz: Double { Double(centihertz) / 100 }

    public var description: String {
        centihertz % 100 == 0 ? "\(centihertz / 100) Hz" : String(format: "%.2f Hz", hz)
    }

    public static func < (a: RefreshRate, b: RefreshRate) -> Bool { a.centihertz < b.centihertz }
}

public struct ModeChoice: Hashable, Codable, Sendable {
    public let size: LogicalSize
    public let hidpi: Bool
    public let rate: RefreshRate

    public init(size: LogicalSize, hidpi: Bool, rate: RefreshRate) {
        self.size = size
        self.hidpi = hidpi
        self.rate = rate
    }
}

public struct DisplayModeInfo: Codable, Equatable, Sendable {
    public let id: Int32
    public let width: Int
    public let height: Int
    public let pixelWidth: Int
    public let pixelHeight: Int
    public let refreshRate: Double
    public let ioFlags: UInt32
    public let usableForDesktopGUI: Bool

    public init(id: Int32, width: Int, height: Int, pixelWidth: Int, pixelHeight: Int,
                refreshRate: Double, ioFlags: UInt32, usableForDesktopGUI: Bool) {
        self.id = id
        self.width = width
        self.height = height
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.refreshRate = refreshRate
        self.ioFlags = ioFlags
        self.usableForDesktopGUI = usableForDesktopGUI
    }

    public var size: LogicalSize { LogicalSize(width, height) }
    public var isHiDPI: Bool { pixelWidth == width * 2 }
    public var isNative: Bool { ioFlags & 0x0200_0000 != 0 }
    public var rate: RefreshRate { RefreshRate(hz: refreshRate) }
    public var choice: ModeChoice { ModeChoice(size: size, hidpi: isHiDPI, rate: rate) }
}
