public enum Format {
    public static func choice(_ choice: ModeChoice) -> String {
        "\(choice.size)\(choice.hidpi ? " HiDPI" : "") · \(choice.rate)"
    }
}
