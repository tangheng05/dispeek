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
        let store = SettingsStore()
        switch command {
        case .help:
            print(CLICommand.usage)
            exit(0)
        case .brightness(let change, let query):
            control(.brightness, "brightness", change, query, store)
        case .contrast(let change, let query):
            control(.contrast, "contrast", change, query, store)
        case .hidpi(let action, let sizes, let query):
            let display = pick(query, DisplaySystem.externalDisplays())
            let note = "Unplug and replug it (or restart) to apply."
            switch action {
            case .status:
                print(display.name)
                switch OverrideInstaller.state(of: display, store: store) {
                case .none: print("HiDPI sizes: none")
                case .ours(let sizes): print("HiDPI sizes: dispeek\(list(sizes))")
                case .foreign(let sizes): print("HiDPI sizes: another app\(list(sizes))")
                }
                print("Active now: \(DisplaySystem.catalog(for: display.id).hasHiDPIAboveHalf ? "yes" : "no")")
            case .install:
                guard let sizes = sizes ?? DisplaySystem.catalog(for: display.id).native.map(ModeCatalog.defaultFavorites) else {
                    fail("Can't tell \(display.name)'s native size.", .unsupported)
                }
                let job = runOverride(display, store) { () throws(OverrideFailure) in
                    try OverrideInstaller.prepareInstall(sizes, for: display, store: store)
                }
                print("Added HiDPI sizes for \(display.name). \(note)")
                if let backup = job.backup { print("BetterDisplay's or another app's file was saved to \(backup).") }
            case .remove:
                let job = runOverride(display, store) { () throws(OverrideFailure) in
                    try OverrideInstaller.prepareRemove(for: display, store: store)
                }
                print(job.backup == nil ? "Removed dispeek's HiDPI sizes for \(display.name). \(note)"
                    : "Put back the previous HiDPI file for \(display.name). \(note)")
            }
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
                let hint = error == .modeNotFound ? " Run `dispeek modes` and try again." : ""
                fail(error.message(for: display) + hint, .unsupported)
            }
            let wanted = Format.choice(target.choice)
            guard let actual = DisplaySystem.catalog(for: display.id).current else {
                fail("Asked for \(wanted), but \(display.name)'s mode can't be read now.", .unsupported)
            }
            guard actual.choice == target.choice else {
                fail("Asked for \(wanted), but \(display.name) is at \(Format.choice(actual.choice)) now.", .unsupported)
            }
            store.update(display.key) { $0.savedMode = actual.choice }
            SettingsStore.appDefaults.synchronize()
            print("\(display.name)  \(Format.choice(actual.choice))")
            exit(0)
        }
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

    private static func control(_ vcp: VCP, _ name: String, _ change: ValueChange?, _ query: String?,
                                _ store: SettingsStore) -> Never {
        let displays = DisplaySystem.externalDisplays()
        let display = pick(query, displays)
        let ids = displays.map(\.id)
        let ddc = DDCController(transport: { DDCChannel.channels(for: ids)[$0] }, safeMode: false)

        func read() -> (raw: Int, max: Int) {
            var reply: DDCReply?
            ddc.read(vcp, on: display.id) { reply = $0 }
            while reply == nil { RunLoop.main.run(mode: .default, before: .distantFuture) }
            switch reply {
            case .value(let current, let max): return (current, max)
            case .unsupported: fail("\(display.name) doesn't support \(name) over DDC.", .unsupported)
            default: fail("\(display.name) doesn't answer brightness commands on this connection.", .unsupported)
            }
        }

        var now = read()
        if let change {
            let target = switch change {
            case .set(let value): DDCPacket.raw(value, max: now.max)
            case .up(let step): DDCPacket.step(raw: now.raw, by: step, max: now.max)
            case .down(let step): DDCPacket.step(raw: now.raw, by: -step, max: now.max)
            }
            let old = now.raw
            let floor = vcp == .brightness ? store.settings[display.key].backlightFloor ?? 0 : 0
            ddc.set(vcp, raw: target, on: display.id)
            now = read()
            // Some monitors fade to the new value.
            for _ in 0..<3 where !DDCPacket.took(target: target, old: old, actual: now.raw, floor: floor) {
                usleep(200_000)
                now = read()
            }
            guard DDCPacket.took(target: target, old: old, actual: now.raw, floor: floor) else {
                fail("\(display.name) didn't take the change. \(name.capitalized) is \(DDCPacket.percent(now.raw, max: now.max)) %.", .unsupported)
            }
            DistributedNotificationCenter.default().postNotificationName(
                Notification.Name(Dispeek.controlsChanged), object: nil, userInfo: nil, deliverImmediately: true)
        }
        print("\(name.capitalized): \(DDCPacket.percent(now.raw, max: now.max)) %")
        exit(0)
    }

    private static func runOverride(_ display: ExternalDisplay, _ store: SettingsStore,
                                    _ prepare: () throws(OverrideFailure) -> OverrideJob) -> OverrideJob {
        do throws(OverrideFailure) {
            let job = try prepare()
            if let failure = OverrideInstaller.runAsAdmin(job.shell) {
                job.discard()
                throw failure
            }
            try OverrideInstaller.finish(job, store: store)
            SettingsStore.appDefaults.synchronize()
            return job
        } catch .cancelled {
            exit(ExitCode.cancelled.rawValue)
        } catch {
            fail(OverrideInstaller.message(for: error, display: display), .unsupported)
        }
    }

    private static func list(_ sizes: [LogicalSize]) -> String {
        sizes.isEmpty ? "" : " (\(sizes.map(\.description).joined(separator: ", ")))"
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

    private static func fail(_ message: String, _ code: ExitCode) -> Never {
        FileHandle.standardError.write(Data((message + "\n").utf8))
        exit(code.rawValue)
    }
}
