public enum Welcome {
    // Offered when a connected monitor has no HiDPI sizes above half of its native size.
    public static func offersHiDPI(catalogs: [ModeCatalog]) -> Bool {
        catalogs.contains { $0.native != nil && !$0.hasHiDPIAboveHalf }
    }
}
