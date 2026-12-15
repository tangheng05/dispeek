import CoreGraphics
import DispeekCore
import Foundation

enum OverrideFailure: Error, Equatable {
    case cancelled, builtIn, noSizes, notOurs, nothingInstalled, failed(String)
}

struct OverrideJob: Sendable {
    let shell: String
    let pair: String
    let path: String
    let expected: Data?
    let backup: String?
    // The new file to copy in; nil for a remove.
    let temp: String?

    var isInstall: Bool { temp != nil }

    func discard() {
        if let temp { try? FileManager.default.removeItem(atPath: temp) }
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
        guard !sizes.isEmpty else { throw .noSizes }
        let (pair, path) = location(of: display, root: root)
        let file = OverrideFile(vendor: display.key.vendor, product: display.key.model, sizes: sizes)
        let temp = FileManager.default.temporaryDirectory.appending(path: "dispeek-override-\(UUID().uuidString)")
        let tempPath = temp.path(percentEncoded: false)
        let written: Data
        do {
            try file.encoded().write(to: temp)
            written = try Data(contentsOf: temp)
        } catch {
            try? FileManager.default.removeItem(at: temp)
            throw .failed(error.localizedDescription)
        }
        guard OverrideFile(data: written) == file, let shell = OverrideCommand.install(from: tempPath, to: path) else {
            try? FileManager.default.removeItem(at: temp)
            throw .failed("dispeek couldn't prepare the file.")
        }
        let backup: String?
        switch state(of: display, store: store, root: root) {
        case .none: backup = nil
        case .ours: backup = store.settings.overrides[pair]?.backup
        case .foreign:
            do {
                backup = try save(path, as: "DisplayVendorID-\(hex(display.key.vendor))-DisplayProductID-\(hex(display.key.model))", in: backups)
            } catch {
                try? FileManager.default.removeItem(at: temp)
                throw .failed("dispeek couldn't save the current file: \(error.localizedDescription)")
            }
        }
        return OverrideJob(shell: shell, pair: pair, path: path, expected: written, backup: backup, temp: tempPath)
    }

    static func prepareRemove(for display: ExternalDisplay, store: SettingsStore,
                              root: String = OverrideFile.root) throws(OverrideFailure) -> OverrideJob {
        guard CGDisplayIsBuiltin(display.id) == 0 else { throw .builtIn }
        let (pair, path) = location(of: display, root: root)
        switch state(of: display, store: store, root: root) {
        case .none: throw .nothingInstalled
        case .foreign: throw .notOurs
        case .ours: break
        }
        let shell: String?
        let expected: Data?
        let backup = store.settings.overrides[pair]?.backup
        if let backup, let data = FileManager.default.contents(atPath: backup) {
            (shell, expected) = (OverrideCommand.install(from: backup, to: path), data)
        } else {
            (shell, expected) = (OverrideCommand.remove(path), nil)
        }
        guard let shell else { throw .failed("dispeek won't pass that path to the shell.") }
        return OverrideJob(shell: shell, pair: pair, path: path, expected: expected,
                           backup: expected == nil ? nil : backup, temp: nil)
    }

    nonisolated static func runAsAdmin(_ shell: String) -> OverrideFailure? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", OverrideCommand.appleScript(shell)]
        let errors = Pipe()
        process.standardError = errors
        do { try process.run() } catch { return .failed(error.localizedDescription) }
        let output = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus != 0 else { return nil }
        let text = String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return text.contains("(-128)") ? .cancelled : .failed(text)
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
        case .failed(let text): "Couldn't change the HiDPI file: \(text)"
        }
    }

    private static func location(of display: ExternalDisplay, root: String) -> (pair: String, path: String) {
        let (vendor, product) = (display.key.vendor, display.key.model)
        return (OverrideFile.pairKey(vendor: vendor, product: product), OverrideFile.path(vendor: vendor, product: product, root: root))
    }

    private static func save(_ path: String, as name: String, in folder: String) throws -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        let target = "\(folder)/\(name)-\(formatter.string(from: Date()))"
        try FileManager.default.copyItem(atPath: path, toPath: target)
        return target
    }

    private static func hex(_ value: UInt32) -> String { String(value, radix: 16) }
}
