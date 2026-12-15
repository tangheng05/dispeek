public enum OverrideCommand {
    public static func install(from source: String, to path: String) -> String? {
        guard safe(source), safe(path) else { return nil }
        return "mkdir -p \(quoted(directory(path))) && install -m 0644 -o root -g wheel \(quoted(source)) \(quoted(path))"
    }

    public static func remove(_ path: String) -> String? {
        guard safe(path) else { return nil }
        let dir = quoted(directory(path))
        return "rm -f \(quoted(path)) && (rmdir \(dir) 2>/dev/null || true)"
    }

    public static func appleScript(_ shell: String) -> String {
        let escaped = shell.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return "do shell script \"\(escaped)\" with administrator privileges"
    }

    private static func safe(_ path: String) -> Bool {
        let bad: Set<Unicode.Scalar> = ["'", "\"", "\\", "\n", "\r", "\0"]
        return path.hasPrefix("/") && !directory(path).isEmpty && !path.unicodeScalars.contains { bad.contains($0) }
    }

    private static func quoted(_ path: String) -> String { "'\(path)'" }

    private static func directory(_ path: String) -> String {
        String(path[..<(path.lastIndex(of: "/") ?? path.startIndex)])
    }
}
