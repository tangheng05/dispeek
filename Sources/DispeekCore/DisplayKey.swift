public struct DisplayKey: Hashable, Codable, CustomStringConvertible, Sendable {
    public let vendor: UInt32
    public let model: UInt32
    public let serial: UInt32

    public init(vendor: UInt32, model: UInt32, serial: UInt32) {
        self.vendor = vendor
        self.model = model
        self.serial = serial
    }

    public var description: String {
        "\(String(vendor, radix: 16))-\(String(model, radix: 16))-\(String(serial, radix: 16))"
    }
}
