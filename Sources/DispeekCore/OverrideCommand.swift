public enum OverrideCommand {
    // What the file must still be when the command runs, or nothing is touched.
    public enum Expect: Equatable, Sendable {
        case absent
        case same(as: String)
    }

    public static let changedMarker = "dispeek-file-changed"

    public static func install(from source: String, to path: String, expecting expect: Expect) -> String? {
        guard safe(source), safe(path), let check = check(expect, path) else { return nil }
        return check + "mkdir -p \(quoted(directory(path))) && install -m 0644 -o root -g wheel \(quoted(source)) \(quoted(path))"
    }

    public static func remove(_ path: String, expecting expect: Expect) -> String? {
        guard safe(path), let check = check(expect, path) else { return nil }
        let dir = quoted(directory(path))
        return check + "rm -f \(quoted(path)) && (rmdir \(dir) 2>/dev/null || true)"
    }

    public static func appleScript(_ shell: String) -> String {
        let escaped = shell.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return "do shell script \"\(escaped)\" with administrator privileges"
    }

    private static func check(_ expect: Expect, _ path: String) -> String? {
        let test: String
        switch expect {
        case .absent: test = "[ ! -e \(quoted(path)) ]"
        case .same(let other):
            guard safe(other) else { return nil }
            test = "cmp -s \(quoted(other)) \(quoted(path))"
        }
        return "\(test) || { echo \(changedMarker) >&2; exit 3; }; "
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
