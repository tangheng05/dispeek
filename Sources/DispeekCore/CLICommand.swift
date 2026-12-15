public enum Density: String, Sendable {
    case hidpi, lodpi
}

public struct UsageError: Error, Equatable, Sendable {
    public let message: String

    public init(_ message: String) {
        self.message = message
    }
}

public enum ExitCode: Int32, Sendable {
    case ok = 0, usage = 1, notFound = 2, unsupported = 3, cancelled = 4
}

public enum HiDPIAction: String, Sendable {
    case status, install, remove
}

public enum ValueChange: Equatable, Sendable { case set(Int), up(Int), down(Int) }

public enum CLICommand: Equatable, Sendable {
    case list(json: Bool)
    case status(json: Bool, display: String?)
    case modes(all: Bool, display: String?)
    case mode(size: LogicalSize, density: Density?, rate: RefreshRate?, display: String?)
    case hidpi(HiDPIAction, sizes: [LogicalSize]?, display: String?)
    case brightness(ValueChange?, display: String?)
    case contrast(ValueChange?, display: String?)
    case preset(String?, display: String?)
    case help
    case version

    public static let usage = """
        dispeek controls your external monitor: resolution, refresh rate, HiDPI sizes, brightness, contrast and presets.

        Usage:
          dispeek list [--json]                              List external displays
          dispeek status [--json] [--display <name|id>]      Show the current and saved mode
          dispeek modes [--all] [--display <name|id>]        List the modes you can pick
          dispeek mode <size> [--hidpi|--lodpi] [--hz <rate>] [--display <name|id>]
                                                             Switch mode, e.g. mode 1920x1080 --hidpi --hz 144
          dispeek hidpi status|remove [--display <name|id>]  Show or remove dispeek's HiDPI sizes
          dispeek hidpi install [--sizes <list>] [--display <name|id>]
                                                             Add HiDPI sizes, e.g. --sizes 1920x1080,2048x1152
          dispeek brightness [<0-100>|+<n>|-<n>] [--display <name|id>]
                                                             Show or set the monitor's brightness
          dispeek contrast [<0-100>|+<n>|-<n>] [--display <name|id>]
                                                             Show or set the monitor's contrast
          dispeek preset [<name>] [--display <name|id>]      List presets, or apply one

        Options:
          --display <name|id>  Only needed with more than one external display
        """

    public static func parse(_ arguments: [String]) throws(UsageError) -> CLICommand {
        guard let first = arguments.first else { return .help }
        switch first {
        case "-h", "--help", "help": return .help
        case "-v", "--version", "version": return .version
        case "list", "status", "modes", "mode", "hidpi", "brightness", "contrast", "preset": break
        default: throw UsageError("Unknown command \"\(first)\".")
        }

        var json = false
        var all = false
        var hidpi = false
        var lodpi = false
        var rate: RefreshRate?
        var display: String?
        var sizes: [LogicalSize]?
        var positional: [String] = []
        var rest = arguments.dropFirst()
        while let argument = rest.popFirst() {
            switch argument {
            case "--json" where first == "list" || first == "status": json = true
            case "--all" where first == "modes": all = true
            case "--hidpi" where first == "mode": hidpi = true
            case "--lodpi" where first == "mode": lodpi = true
            case "--hz" where first == "mode":
                guard let value = rest.popFirst(), let hz = Double(value), hz > 0, hz <= 1000 else {
                    throw UsageError("--hz needs a number like 144.")
                }
                rate = RefreshRate(hz: hz)
            case "--sizes" where first == "hidpi" && positional.first == "install":
                let parsed = rest.popFirst().map { $0.split(separator: ",", omittingEmptySubsequences: false).map { LogicalSize(parsing: String($0)) } }
                let limit = OverrideFile.sizeLimit
                guard let parsed, !parsed.isEmpty,
                      parsed.allSatisfy({ $0.map { limit ~= $0.width && limit ~= $0.height } ?? false }) else {
                    throw UsageError("--sizes needs sizes like 1920x1080,2048x1152.")
                }
                sizes = parsed.compactMap { $0 }
            case "--display" where first != "list":
                guard let value = rest.popFirst(), !value.isEmpty, !value.hasPrefix("-") else {
                    throw UsageError("--display needs a name or id.")
                }
                display = value
            case _ where (first == "brightness" || first == "contrast") && argument.hasPrefix("-")
                && argument.dropFirst().allSatisfy(\.isASCIIDigit):
                positional.append(argument)
            case _ where argument.hasPrefix("-"):
                throw UsageError("Unknown option \"\(argument)\".")
            default:
                positional.append(argument)
            }
        }

        if first == "mode" {
            guard let text = positional.first else { throw UsageError("mode needs a size like 1920x1080.") }
            guard let size = LogicalSize(parsing: text) else {
                throw UsageError("\"\(text)\" isn't a size like 1920x1080.")
            }
            if let extra = positional.dropFirst().first { throw UsageError("Unexpected argument \"\(extra)\".") }
            if hidpi && lodpi { throw UsageError("Use --hidpi or --lodpi, not both.") }
            return .mode(size: size, density: hidpi ? .hidpi : lodpi ? .lodpi : nil, rate: rate, display: display)
        }
        if first == "brightness" || first == "contrast" {
            var change: ValueChange?
            if let text = positional.first {
                let digits = text.hasPrefix("+") || text.hasPrefix("-") ? text.dropFirst() : Substring(text)
                guard !digits.isEmpty, digits.allSatisfy(\.isASCIIDigit), let n = Int(digits), n <= 100 else {
                    throw UsageError("\(first) needs 0-100, +n or -n.")
                }
                change = text.hasPrefix("+") ? .up(n) : text.hasPrefix("-") ? .down(n) : .set(n)
            }
            if let extra = positional.dropFirst().first { throw UsageError("Unexpected argument \"\(extra)\".") }
            return first == "brightness" ? .brightness(change, display: display) : .contrast(change, display: display)
        }
        if first == "preset" {
            guard positional.count <= 1 else { throw UsageError("preset takes one name; quote names with spaces.") }
            return .preset(positional.first, display: display)
        }
        if first == "hidpi" {
            guard let text = positional.first, let action = HiDPIAction(rawValue: text) else {
                throw UsageError("hidpi needs status, install or remove.")
            }
            if let extra = positional.dropFirst().first { throw UsageError("Unexpected argument \"\(extra)\".") }
            return .hidpi(action, sizes: sizes, display: display)
        }
        if let extra = positional.first { throw UsageError("Unexpected argument \"\(extra)\".") }
        switch first {
        case "list": return .list(json: json)
        case "status": return .status(json: json, display: display)
        default: return .modes(all: all, display: display)
        }
    }
}

private extension Character {
    var isASCIIDigit: Bool { ("0"..."9").contains(self) }
}
