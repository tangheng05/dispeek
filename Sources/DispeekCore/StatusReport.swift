import Foundation

public struct StatusReport: Codable, Equatable, Sendable {
    public struct Mode: Codable, Equatable, Sendable {
        public let width, height: Int
        public let hidpi: Bool
        public let hz: Double

        public init(_ choice: ModeChoice) {
            width = choice.size.width
            height = choice.size.height
            hidpi = choice.hidpi
            hz = choice.rate.hz
        }
    }

    public struct Display: Codable, Equatable, Sendable {
        public let name: String
        public let key: String
        public let current: Mode
        public let savedMode: Mode?
        public let keepMode: Bool

        public init(name: String, key: String, current: Mode, savedMode: Mode?, keepMode: Bool) {
            self.name = name
            self.key = key
            self.current = current
            self.savedMode = savedMode
            self.keepMode = keepMode
        }

        private enum CodingKeys: String, CodingKey {
            case name, key, current, savedMode, keepMode
        }

        public func encode(to encoder: any Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(name, forKey: .name)
            try container.encode(key, forKey: .key)
            try container.encode(current, forKey: .current)
            try container.encode(savedMode, forKey: .savedMode)
            try container.encode(keepMode, forKey: .keepMode)
        }
    }

    public let displays: [Display]

    public init(displays: [Display]) {
        self.displays = displays
    }

    public func json() -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return String(decoding: (try? encoder.encode(self)) ?? Data(), as: UTF8.self)
    }
}
