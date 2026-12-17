public enum Welcome {
    // The first monitor with no HiDPI sizes above half of its native size and no override of ours waiting for a replug.
    public static func hiDPIOffer(catalogs: [ModeCatalog], ours: [Bool]) -> Int? {
        catalogs.indices.first { catalogs[$0].native != nil && !catalogs[$0].hasHiDPIAboveHalf && !(ours.indices.contains($0) && ours[$0]) }
    }
}
