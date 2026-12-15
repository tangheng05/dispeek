public struct ServiceCandidate: Sendable {
    public let vendor, product: UInt32
    public let serial: UInt32
    public let name: String?
    public let location: String?

    public init(vendor: UInt32, product: UInt32, serial: UInt32, name: String?, location: String?) {
        self.vendor = vendor
        self.product = product
        self.serial = serial
        self.name = name
        self.location = location
    }
}

public struct DisplayInfo: Sendable {
    public let id: UInt32
    public let vendor, product, serial: UInt32
    public let name: String?
    public let location: String?

    public init(id: UInt32, vendor: UInt32, product: UInt32, serial: UInt32, name: String?, location: String?) {
        self.id = id
        self.vendor = vendor
        self.product = product
        self.serial = serial
        self.name = name
        self.location = location
    }
}

public enum ServiceMatcher {
    static func score(_ d: DisplayInfo, _ s: ServiceCandidate) -> Int {
        var score = 0
        if d.vendor == s.vendor { score += 1 }
        if d.product == s.product { score += 1 }
        if d.serial == s.serial && d.serial != 0 { score += 1 }
        if let n = d.name, n == s.name { score += 1 }
        if let l = d.location, l == s.location { score += 10 }
        return score
    }

    public static func match(_ displays: [DisplayInfo], _ services: [ServiceCandidate]) -> [UInt32: Int] {
        if displays.count == 1, services.count == 1 { return [displays[0].id: 0] }
        var pairs: [(score: Int, display: Int, service: Int)] = []
        for (i, d) in displays.enumerated() {
            for (j, s) in services.enumerated() {
                let value = score(d, s)
                if value > 0 { pairs.append((value, i, j)) }
            }
        }
        pairs.sort { ($1.score, $0.display, $0.service) < ($0.score, $1.display, $1.service) }
        var result: [UInt32: Int] = [:]
        var used = Set<Int>()
        for pair in pairs where result[displays[pair.display].id] == nil && !used.contains(pair.service) {
            result[displays[pair.display].id] = pair.service
            used.insert(pair.service)
        }
        return result
    }
}
