public enum Welcome {
    // The first monitor with no HiDPI sizes above half of its native size.
    public static func hiDPIOffer(catalogs: [ModeCatalog]) -> Int? {
        catalogs.firstIndex { $0.native != nil && !$0.hasHiDPIAboveHalf }
    }
}
