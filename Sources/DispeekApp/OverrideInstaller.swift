import CoreGraphics
import DispeekCore
import Foundation

enum OverrideFailure: Error, Equatable {
    case cancelled, builtIn, noSizes, notOurs, nothingInstalled, changed, backupMissing, failed(String)
}

struct OverrideJob: Sendable {
    let shell: String
    let pair: String
    let path: String
    let expected: Data?
    let backup: String?
    let isInstall: Bool
    // Holds the new file and a snapshot of the current one.
    let folder: String

    func discard() {
        try? FileManager.default.removeItem(atPath: folder)
    }
}

@MainActor
enum OverrideInstaller {
    static let backups = URL.applicationSupportDirectory.appending(path: "dispeek/backups").path(percentEncoded: false)

    static func state(of display: ExternalDisplay, store: SettingsStore, root: String = OverrideFile.root) -> OverrideState {
        let (pair, path) = location(of: display, root: root)
        return OverrideState.of(FileManager.default.contents(atPath: path), recorded: store.settings.overrides[pair])
    }

    static func prepareInstall(_ sizes: [LogicalSize], for display: ExternalDisplay, store: SettingsStore,
                               root: String = OverrideFile.root, backups: String = backups) throws(OverrideFailure) -> OverrideJob {
        guard CGDisplayIsBuiltin(display.id) == 0 else { throw .builtIn }
        let file = OverrideFile(vendor: display.key.vendor, product: display.key.model, sizes: sizes)
        guard !file.entries.isEmpty else { throw .noSizes }
        let (pair, path) = location(of: display, root: root)
        let current = FileManager.default.contents(atPath: path)
        let folder = try makeFolder()
        do throws(OverrideFailure) {
            let new = try write(file.encoded(), to: "\(folder)/override")
            guard let written = FileManager.default.contents(atPath: new), OverrideFile(data: written) == file else {
                throw .failed("dispeek couldn't prepare the file.")
            }
            let expect: OverrideCommand.Expect
            let backup: String?
            switch OverrideState.of(current, recorded: store.settings.overrides[pair]) {
            case .none:
                (expect, backup) = (.absent, nil)
            case .ours:
                (expect, backup) = (.same(as: try write(current, to: "\(folder)/current")), store.settings.overrides[pair]?.backup)
            case .foreign:
                try createFolder(backups)
                let saved = try write(current, to: "\(backups)/DisplayVendorID-\(hex(display.key.vendor))-DisplayProductID-\(hex(display.key.model))-\(stamp())")
                (expect, backup) = (.same(as: saved), saved)
            }
            guard let shell = OverrideCommand.install(from: new, to: path, expecting: expect) else { throw .failed(unsafe) }
            return OverrideJob(shell: shell, pair: pair, path: path, expected: written, backup: backup, isInstall: true, folder: folder)
        } catch {
            try? FileManager.default.removeItem(atPath: folder)
            throw error
        }
    }

    static func prepareRemove(for display: ExternalDisplay, store: SettingsStore,
                              root: String = OverrideFile.root) throws(OverrideFailure) -> OverrideJob {
        guard CGDisplayIsBuiltin(display.id) == 0 else { throw .builtIn }
        let (pair, path) = location(of: display, root: root)
        let current = FileManager.default.contents(atPath: path)
        let backup = store.settings.overrides[pair]?.backup
        switch OverrideState.of(current, recorded: store.settings.overrides[pair]) {
        case .none: throw .nothingInstalled
        case .foreign: throw .notOurs
        case .ours: break
        }
        let restored = backup.flatMap { FileManager.default.contents(atPath: $0) }
        if backup != nil && restored == nil { throw .backupMissing }
        let folder = try makeFolder()
        do throws(OverrideFailure) {
            let snapshot = OverrideCommand.Expect.same(as: try write(current, to: "\(folder)/current"))
            let shell = if let backup {
                OverrideCommand.install(from: backup, to: path, expecting: snapshot)
            } else {
                OverrideCommand.remove(path, expecting: snapshot)
            }
            guard let shell else { throw .failed(unsafe) }
            return OverrideJob(shell: shell, pair: pair, path: path, expected: restored, backup: backup, isInstall: false, folder: folder)
        } catch {
            try? FileManager.default.removeItem(atPath: folder)
            throw error
        }
    }

    nonisolated static func runAsAdmin(_ shell: String) -> OverrideFailure? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", OverrideCommand.appleScript(shell)]
        let errors = Pipe()
        process.standardError = errors
        process.standardOutput = FileHandle.nullDevice
        do { try process.run() } catch { return .failed(error.localizedDescription) }
        let output = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus == 0 ? nil : failure(String(decoding: output, as: UTF8.self))
    }

    nonisolated static func failure(_ stderr: String) -> OverrideFailure {
        let text = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.contains("(-128)") { return .cancelled }
        return text.contains(OverrideCommand.changedMarker) ? .changed : .failed(text)
    }

    static func finish(_ job: OverrideJob, store: SettingsStore) throws(OverrideFailure) {
        defer { job.discard() }
        guard FileManager.default.contents(atPath: job.path) == job.expected else {
            throw .failed("The override file isn't what dispeek wrote.")
        }
        let record = job.isInstall ? job.expected.map { OverrideRecord(sha256: OverrideFile.sha256($0), backup: job.backup) } : nil
        store.updateOverride(job.pair, record)
    }

    static func message(for failure: OverrideFailure, display: ExternalDisplay) -> String {
        switch failure {
        case .cancelled: ""
        case .builtIn: "The built-in display can't be changed."
        case .noSizes: "\(display.name) has no HiDPI sizes to add."
        case .notOurs: "The HiDPI file for \(display.name) was made by another app, so dispeek left it alone."
        case .nothingInstalled: "dispeek hasn't added HiDPI sizes for \(display.name)."
        case .changed: "The HiDPI file for \(display.name) changed while dispeek was waiting for your password. Try again."
        case .backupMissing: "The backup of the previous HiDPI file for \(display.name) is missing, so dispeek left its own file in place."
        case .failed(let text): "Couldn't change the HiDPI file: \(text)"
        }
    }

    private static func location(of display: ExternalDisplay, root: String) -> (pair: String, path: String) {
        let (vendor, product) = (display.key.vendor, display.key.model)
        return (OverrideFile.pairKey(vendor: vendor, product: product), OverrideFile.path(vendor: vendor, product: product, root: root))
    }

    private static let unsafe = "dispeek won't pass that path to the shell."

    private static func makeFolder() throws(OverrideFailure) -> String {
        let folder = FileManager.default.temporaryDirectory.appending(path: "dispeek-\(UUID().uuidString)").path(percentEncoded: false)
        try createFolder(folder)
        return folder
    }

    private static func createFolder(_ path: String) throws(OverrideFailure) {
        do {
            try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        } catch {
            throw .failed(error.localizedDescription)
        }
    }

    private static func write(_ data: Data?, to path: String) throws(OverrideFailure) -> String {
        do {
            try (data ?? Data()).write(to: URL(fileURLWithPath: path), options: .withoutOverwriting)
        } catch {
            throw .failed(error.localizedDescription)
        }
        return path
    }

    private static func stamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: Date())
    }

    private static func hex(_ value: UInt32) -> String { String(value, radix: 16) }
}
