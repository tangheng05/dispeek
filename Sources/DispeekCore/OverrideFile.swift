import CryptoKit
import Foundation

public struct ScaleEntry: Equatable, Sendable {
    public let width, height: Int
    public let hidpi: Bool

    public init(width: Int, height: Int, hidpi: Bool) {
        self.width = width
        self.height = height
        self.hidpi = hidpi
    }
}

public struct OverrideFile: Equatable, Sendable {
    public var vendor: UInt32
    public var product: UInt32
    public var entries: [ScaleEntry]

    public init(vendor: UInt32, product: UInt32, sizes: [LogicalSize]) {
        self.vendor = vendor
        self.product = product
        var seen = Set<LogicalSize>()
        entries = sizes.filter { Self.sizeLimit ~= $0.width && Self.sizeLimit ~= $0.height && seen.insert($0).inserted }.flatMap { size in
            [ScaleEntry(width: size.width * 2, height: size.height * 2, hidpi: false),
             ScaleEntry(width: size.width * 2, height: size.height * 2, hidpi: true)]
        }
    }

    public init?(data: Data) {
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let vendor = plist["DisplayVendorID"] as? Int, let product = plist["DisplayProductID"] as? Int,
              let raw = plist["scale-resolutions"] as? [Data],
              let v = UInt32(exactly: vendor), let p = UInt32(exactly: product) else { return nil }
        self.vendor = v
        self.product = p
        entries = raw.compactMap { item in
            guard [8, 12, 16].contains(item.count) else { return nil }
            let bytes = [UInt8](item)
            func word(_ i: Int) -> Int {
                bytes[i..<i + 4].reduce(0) { $0 << 8 | Int($1) }
            }
            return ScaleEntry(width: word(0), height: word(4), hidpi: item.count > 8)
        }
    }

    public func encoded() -> Data {
        func word(_ value: Int) -> [UInt8] { (0..<4).reversed().map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) } }
        let items = entries.map { entry -> Data in
            var bytes = word(entry.width) + word(entry.height)
            if entry.hidpi { bytes += word(9) + word(0x0020_0000) }
            return Data(bytes)
        }
        let plist: [String: Any] = ["DisplayVendorID": Int(vendor), "DisplayProductID": Int(product), "scale-resolutions": items]
        return (try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)) ?? Data()
    }

    public var hidpiSizes: [LogicalSize] {
        Set(entries.filter(\.hidpi).map { LogicalSize($0.width / 2, $0.height / 2) }).sorted()
    }

    public static let sizeLimit = 1...8192

    public static let root = "/Library/Displays/Contents/Resources/Overrides"

    public static func path(vendor: UInt32, product: UInt32, root: String = root) -> String {
        "\(root)/DisplayVendorID-\(String(vendor, radix: 16))/DisplayProductID-\(String(product, radix: 16))"
    }

    public static func pairKey(vendor: UInt32, product: UInt32) -> String {
        "\(String(vendor, radix: 16))-\(String(product, radix: 16))"
    }

    public static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

public struct OverrideRecord: Codable, Equatable, Sendable {
    public var sha256: String
    public var backup: String?

    public init(sha256: String, backup: String?) {
        self.sha256 = sha256
        self.backup = backup
    }
}

public enum OverrideState: Equatable, Sendable {
    case none, ours([LogicalSize]), foreign([LogicalSize])

    // The sizes ticked in Settings: dispeek's own, or the defaults it would add.
    public func chosenSizes(native: LogicalSize) -> Set<LogicalSize> {
        if case .ours(let sizes) = self { Set(sizes) } else { Set(ModeCatalog.defaultFavorites(native: native)) }
    }

    public static func of(_ data: Data?, recorded: OverrideRecord?) -> OverrideState {
        guard let data else { return .none }
        let sizes = OverrideFile(data: data)?.hidpiSizes ?? []
        return OverrideFile.sha256(data) == recorded?.sha256 ? .ours(sizes) : .foreign(sizes)
    }
}
