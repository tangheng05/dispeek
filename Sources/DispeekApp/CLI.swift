import AppKit
import DispeekCore

@MainActor
enum CLI {
    static func isInvoked(_ arguments: [String]) -> Bool {
        let name = URL(fileURLWithPath: arguments.first ?? "").lastPathComponent
        guard let first = arguments.dropFirst().first else { return name == "dispeek" }
        return name == "dispeek" || !first.hasPrefix("-") || ["-h", "--help", "-v", "--version"].contains(first)
    }

    static func run(_ arguments: [String]) -> Never {
        let command: CLICommand
        do {
            command = try CLICommand.parse(arguments)
        } catch {
            fail(error.message + "\n\n" + CLICommand.usage, .usage)
        }
        let store = SettingsStore(defaults: defaults)
        switch command {
        case .help:
            print(CLICommand.usage)
            exit(0)
        case .version:
            print("dispeek \(appBundle?.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev")")
            exit(0)
        case .list(let json):
            let displays = DisplaySystem.externalDisplays()
            if json { printJSON(report(displays, store, withSaved: false)) }
            if displays.isEmpty { noDisplays() }
            for item in report(displays, store, withSaved: false).displays {
                print("\(item.name)  \(item.key)  \(Format.choice(choice(item.current)))")
            }
            exit(0)
        case .status(let json, let query):
            let displays = DisplaySystem.externalDisplays()
            let chosen = query == nil ? displays : [pick(query, displays)]
            let status = report(chosen, store, withSaved: true)
            if json { printJSON(status) }
            if chosen.isEmpty { noDisplays() }
            for item in status.displays {
                print("\(item.name)  \(item.key)")
                print("  Current: \(Format.choice(choice(item.current)))")
                print("  Saved: \(item.savedMode.map { Format.choice(choice($0)) } ?? "none")")
                print("  Keep mode: \(item.keepMode ? "yes" : "no")")
            }
            exit(0)
        case .modes(let all, let query):
            let display = pick(query, DisplaySystem.externalDisplays())
            let catalog = DisplaySystem.catalog(for: display.id)
            let settings = store.settings[display.key]
            let favorites = settings.favorites ?? catalog.native.map(ModeCatalog.defaultFavorites) ?? []
            print(display.name)
            for option in catalog.sizeOptions(favorites: favorites, showAll: all || settings.showAllSizes) {
                let rates = catalog.rates(for: option.size, hidpi: option.hidpi).map { String($0.description.dropLast(3)) }
                print("\(option.isCurrent ? "*" : " ") \(option.size)\(option.hidpi ? " HiDPI" : "")  \(rates.joined(separator: " "))")
            }
            exit(0)
        case .mode(let size, let density, let rate, let query):
            let display = pick(query, DisplaySystem.externalDisplays())
            let catalog = DisplaySystem.catalog(for: display.id)
            let target: DisplayModeInfo
            switch catalog.resolve(size: size, hidpi: density.map { $0 == .hidpi }, rate: rate) {
            case .success(let mode): target = mode
            case .failure(let error): fail(message(for: error, display: display, catalog: catalog, size: size, hidpi: density.map { $0 == .hidpi }), .unsupported)
            }
            do {
                try DisplaySystem.apply(target, to: display.id)
            } catch {
                fail(message(for: error, display: display), .unsupported)
            }
            let wanted = Format.choice(target.choice)
            guard let actual = DisplaySystem.catalog(for: display.id).current else {
                fail("Asked for \(wanted), but \(display.name)'s mode can't be read now.", .unsupported)
            }
            guard actual.choice == target.choice else {
                fail("Asked for \(wanted), but \(display.name) is at \(Format.choice(actual.choice)) now.", .unsupported)
            }
            store.update(display.key) { $0.savedMode = actual.choice }
            defaults.synchronize()
            print("\(display.name)  \(Format.choice(actual.choice))")
            exit(0)
        }
    }

    private static var defaults: UserDefaults {
        if Bundle.main.bundleIdentifier == Dispeek.bundleID { return .standard }
        return UserDefaults(suiteName: Dispeek.bundleID) ?? .standard
    }

    private static var appBundle: Bundle? {
        guard let executable = Bundle.main.executableURL?.resolvingSymlinksInPath() else { return nil }
        return Bundle(url: executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent())
    }

    private static func report(_ displays: [ExternalDisplay], _ store: SettingsStore, withSaved: Bool) -> StatusReport {
        let settings = store.settings
        return StatusReport(displays: displays.compactMap { display in
            guard let current = DisplaySystem.catalog(for: display.id).current else { return nil }
            return StatusReport.Display(
                name: display.name, key: display.key.description, current: .init(current.choice),
                savedMode: withSaved ? settings[display.key].savedMode.map { .init($0) } : nil,
                keepMode: settings[display.key].keepMode)
        })
    }

    private static func choice(_ mode: StatusReport.Mode) -> ModeChoice {
        ModeChoice(size: LogicalSize(mode.width, mode.height), hidpi: mode.hidpi, rate: RefreshRate(hz: mode.hz))
    }

    private static func printJSON(_ report: StatusReport) -> Never {
        print(report.json())
        exit(0)
    }

    private static func noDisplays() -> Never {
        print("No external display connected.")
        exit(0)
    }

    private static func pick(_ query: String?, _ displays: [ExternalDisplay]) -> ExternalDisplay {
        if displays.isEmpty { fail("No external display connected.", .notFound) }
        if let match = DisplaySystem.find(query, in: displays) { return match }
        let names = displays.map { "\($0.name) (\($0.key), id \($0.id))" }.joined(separator: ", ")
        if let query { fail("No single display matches \"\(query)\". Connected: \(names).", .notFound) }
        fail("More than one external display is connected: \(names). Pick one with --display.", .notFound)
    }

    private static func message(for error: ResolveError, display: ExternalDisplay, catalog: ModeCatalog, size requested: LogicalSize, hidpi: Bool?) -> String {
        switch error {
        case .noSuchSize(let size):
            let sizes = catalog.sizeOptions(favorites: catalog.native.map(ModeCatalog.defaultFavorites) ?? [], showAll: false)
                .map { $0.size.description }
            return "\(size) isn't available on \(display.name). Try \(sizes.joined(separator: ", ")), or see `dispeek modes --all`."
        case .noSuchDensity(let size, let hidpi):
            return "\(size) isn't available as \(hidpi ? "HiDPI" : "non-HiDPI")."
        case .noSuchRate(let rate, let available):
            let density = hidpi ?? catalog.usable.contains { $0.isHiDPI && $0.size == requested }
            return "\(requested)\(density ? " HiDPI" : "") doesn't run at \(rate). Available: \(available.map { String($0.description.dropLast(3)) }.joined(separator: ", ")) Hz."
        }
    }

    private static func message(for error: DisplayError, display: ExternalDisplay) -> String {
        switch error {
        case .builtIn: "The built-in display can't be changed."
        case .mirrored: "\(display.name) is mirrored, and changing it would change the built-in display too. Turn off mirroring in System Settings → Displays first."
        case .modeNotFound: "\(display.name) no longer offers that mode. Run `dispeek modes` and try again."
        case .configurationFailed(let code): "macOS refused the change (error \(code))."
        }
    }

    private static func fail(_ message: String, _ code: ExitCode) -> Never {
        FileHandle.standardError.write(Data((message + "\n").utf8))
        exit(code.rawValue)
    }
}
