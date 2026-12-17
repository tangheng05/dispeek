import AppKit
import DispeekCore
import SwiftUI

enum SettingsPane: CaseIterable {
    case displays, general

    var title: String {
        switch self {
        case .displays: "Displays"
        case .general: "General"
        }
    }

    var symbol: String {
        switch self {
        case .displays: "display"
        case .general: "gearshape"
        }
    }

    @MainActor
    func controller(model: AppModel, recorder: ShortcutRecorder, maxHeight: CGFloat) -> NSViewController {
        switch self {
        case .displays: Self.host(DisplaysPane(model: model, recorder: recorder).pane(maxHeight: maxHeight))
        case .general: Self.host(GeneralPane(model: model).pane(maxHeight: maxHeight))
        }
    }

    @MainActor
    private static func host(_ view: some View) -> NSViewController {
        let hosting = NSHostingController(rootView: view)
        hosting.sizingOptions = .preferredContentSize
        return hosting
    }
}

private extension View {
    func pane(maxHeight: CGFloat) -> some View {
        CappedHeight(limit: maxHeight) {
            formStyle(.grouped)
                .scrollBounceBehavior(.basedOnSize)
        }
        .frame(width: 540)
    }

    func footnote() -> some View {
        font(.callout)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

// As tall as its content, up to a limit; past that the form scrolls.
private struct CappedHeight: Layout {
    let limit: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let size = subviews.first?.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) ?? .zero
        return CGSize(width: size.width, height: min(size.height, limit))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
    }
}

struct DisplaysPane: View {
    let model: AppModel
    let recorder: ShortcutRecorder
    @State private var selected: CGDirectDisplayID?

    var body: some View {
        let state = model.displays.first { $0.id == selected } ?? model.displays.first
        Form {
            if let state {
                Section {
                    if model.displays.count > 1 {
                        Picker("Display", selection: Binding(get: { state.id }, set: { selected = $0 })) {
                            ForEach(model.displays) { Text($0.display.name).tag($0.id) }
                        }
                    } else {
                        LabeledContent("Display", value: state.display.name)
                    }
                    // With nothing saved there's nothing to keep.
                    Toggle("Keep this mode after replug and sleep",
                           isOn: Binding(get: { state.settings.keepMode && state.settings.savedMode != nil }, set: { model.setKeepMode($0, on: state.id) }))
                    Toggle("Keep brightness and contrast after replug",
                           isOn: Binding(get: { state.settings.keepLevels }, set: { model.setKeepLevels($0, on: state.id) }))
                    Toggle("Show all sizes", isOn: Binding(get: { state.settings.showAllSizes }, set: { model.setShowAllSizes($0, on: state.id) }))
                } footer: {
                    if let notice = state.notice {
                        Text(notice).footnote()
                    }
                }
                ContrastSection(state: state, model: model)
                HiDPISection(state: state, model: model)
                    .id(state.id)
                PresetSection(state: state, model: model, recorder: recorder)
            } else {
                Section {
                    Label("No external display connected", systemImage: "display")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 16)
                } footer: {
                    Text("Connect one to choose its HiDPI sizes and presets.").footnote()
                }
            }
        }
        .onDisappear { recorder.stop() }
    }
}

private struct ContrastSection: View {
    let state: DisplayState
    let model: AppModel

    var body: some View {
        if state.ddc == .ok, let contrast = state.contrast {
            let id = state.id
            Section {
                LabeledContent("Contrast") {
                    Slider(value: Binding(get: { Double(contrast) }, set: { model.setContrast(Int($0.rounded()), on: id) }), in: 0...100) { editing in
                        model.setDragging(editing, .contrast, on: id)
                    }
                    .frame(width: 220)
                    .accessibilityLabel("Contrast")
                    .accessibilityValue("\(contrast) percent")
                }
            }
        }
    }
}

private struct HiDPISection: View {
    let state: DisplayState
    let model: AppModel
    // Nil until the user ticks something.
    @State private var edited: Set<LogicalSize>?

    var body: some View {
        if let native = state.catalog.native {
            let installed = state.hidpi.chosenSizes(native: native)
            let chosen = edited ?? installed
            Section {
                LabeledContent("HiDPI sizes", value: state.hidpiStatus)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), alignment: .leading), count: 4), alignment: .leading, spacing: 8) {
                    ForEach(installed.union(ModeCatalog.hidpiSteps(native: native)).sorted(), id: \.self) { size in
                        Toggle(size.shown, isOn: Binding(get: { chosen.contains(size) }, set: { on in
                            edited = on ? chosen.union([size]) : chosen.subtracting([size])
                        }))
                        .toggleStyle(.checkbox)
                        .monospacedDigit()
                        .accessibilityLabel(size.spoken)
                    }
                }
                HStack {
                    if model.overrideRunning { ProgressView().controlSize(.small) }
                    Spacer()
                    if state.hidpiIsOurs {
                        Button("Remove HiDPI sizes") { model.removeHiDPI(on: state.id) }
                    }
                    Button(state.hidpiIsOurs ? "Update HiDPI sizes" : "Add HiDPI sizes") { model.installHiDPI(chosen.sorted(), on: state.id) }
                        .disabled(chosen.isEmpty || state.hidpiIsOurs && chosen == installed)
                }
            } footer: {
                Text((state.hidpiWarning.map { $0 + " " } ?? "") + "macOS asks for your password, and the monitor has to be replugged afterwards.")
                    .footnote()
            }
            .disabled(model.overrideRunning)
            .onChange(of: state.hidpi) { edited = nil }
        }
    }
}

private struct PresetSection: View {
    let state: DisplayState
    let model: AppModel
    let recorder: ShortcutRecorder
    @FocusState private var renaming: UUID?

    var body: some View {
        let presets = state.presets
        let id = state.id
        Section {
            ForEach(presets) { preset in
                PresetRow(preset: preset, state: state, model: model, recorder: recorder,
                          isFirst: preset.id == presets.first?.id, isLast: preset.id == presets.last?.id, renaming: $renaming)
                    // Defaults have the same IDs on every display.
                    .id("\(id) \(preset.id)")
            }
            HStack {
                if presets.isEmpty { Text("No presets").foregroundStyle(.secondary) }
                Spacer()
                Button("Add preset from current settings") { model.addPreset(on: id) { renaming = $0 } }
            }
        } header: {
            Text("Presets")
        } footer: {
            Text("Shortcuts work in every app while this display is connected.").footnote()
        }
    }
}

private struct PresetRow: View {
    let preset: Preset
    let state: DisplayState
    let model: AppModel
    let recorder: ShortcutRecorder
    let isFirst: Bool
    let isLast: Bool
    let renaming: FocusState<UUID?>.Binding
    @State private var name: String
    @State private var confirmingDelete = false

    init(preset: Preset, state: DisplayState, model: AppModel, recorder: ShortcutRecorder,
         isFirst: Bool, isLast: Bool, renaming: FocusState<UUID?>.Binding) {
        self.preset = preset
        self.state = state
        self.model = model
        self.recorder = recorder
        self.isFirst = isFirst
        self.isLast = isLast
        self.renaming = renaming
        _name = State(initialValue: preset.name)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                TextField("Name", text: Binding(get: { name }, set: { rename($0) }))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .focused(renaming, equals: preset.id)
                    .onSubmit { renaming.wrappedValue = nil }
                    // An empty name isn't saved.
                    .onChange(of: renaming.wrappedValue) { if renaming.wrappedValue != preset.id { name = preset.name } }
                ShortcutField(preset: preset, owner: owner, recorder: recorder)
                Menu {
                    Button("Move up") { model.editPresets(on: state.id) { $0.move(preset.id, by: -1) } }
                        .disabled(isFirst)
                    Button("Move down") { model.editPresets(on: state.id) { $0.move(preset.id, by: 1) } }
                        .disabled(isLast)
                    Divider()
                    Button("Delete…", role: .destructive) { confirmingDelete = true }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("More for \(preset.name)")
                .confirmationDialog("Delete \"\(preset.name)\"?", isPresented: Binding(get: { confirmingDelete }, set: { confirmingDelete = $0 })) {
                    Button("Delete", role: .destructive) { model.editPresets(on: state.id) { $0.removeAll { $0.id == preset.id } } }
                }
            }
            HStack(spacing: 0) {
                sizePicker
                    .frame(width: 200, alignment: .leading)
                levelPicker("Brightness", preset.brightness) { $0.brightness = $1 }
                    .frame(width: 150, alignment: .leading)
                levelPicker("Contrast", preset.contrast) { $0.contrast = $1 }
            }
            .font(.callout)
            .controlSize(.small)
            if let problem {
                Text(problem)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 2)
    }

    private var owner: ShortcutOwner { ShortcutOwner(display: state.display.key, preset: preset.id) }

    private var problem: String? {
        if let refused = recorder.refused, refused.owner == owner, let text = model.conflict(refused.combo, for: owner) { return text }
        return model.shortcutProblems[owner]
    }

    // Text fields also report the same text when they appear.
    private func rename(_ new: String) {
        guard new != name else { return }
        name = new
        edit { $0.rename(to: new) }
    }

    private func edit(_ change: (inout Preset) -> Void) {
        model.editPresets(on: state.id) { $0.update(preset.id, change) }
    }

    private struct Size: Hashable {
        var size: LogicalSize?
        var hidpi: Bool?
    }

    private var sizePicker: some View {
        let current = Size(size: preset.size, hidpi: preset.size == nil ? nil : preset.hidpi)
        let offered = state.catalog.sizeOptions(favorites: state.sizes, showAll: state.settings.showAllSizes).map { Size(size: $0.size, hidpi: $0.hidpi) }
        return labelled("Size", Picker("Size of \(preset.name)", selection: Binding(get: { current }, set: { new in
            // The old rate may not exist at the new size.
            edit { ($0.size, $0.hidpi, $0.rate) = (new.size, new.hidpi, nil) }
        })) {
            Text("Keep").tag(Size())
            Divider()
            ForEach(offered.contains(current) || current.size == nil ? offered : offered + [current], id: \.self) { option in
                Text((option.size?.shown ?? "") + (option.hidpi == true ? " HiDPI" : "")).tag(option)
            }
        })
    }

    private func levelPicker(_ title: String, _ level: Int?, _ set: @escaping @MainActor (inout Preset, Int?) -> Void) -> some View {
        labelled(title, Picker("\(title) of \(preset.name)", selection: Binding(get: { level }, set: { new in edit { set(&$0, new) } })) {
            Text("Keep").tag(Int?.none)
            Divider()
            ForEach(Set(stride(from: 0, through: 100, by: 5)).union(level.map { [$0] } ?? []).sorted(by: >), id: \.self) { percent in
                Text("\(percent) %").tag(Int?.some(percent))
            }
        })
    }

    private func labelled(_ title: String, _ picker: some View) -> some View {
        HStack(spacing: 4) {
            Text(title)
                .foregroundStyle(.secondary)
                .fixedSize()
                .accessibilityHidden(true)
            picker
                .labelsHidden()
                .fixedSize()
        }
    }
}

// Click, then press the new combination.
private struct ShortcutField: View {
    let preset: Preset
    let owner: ShortcutOwner
    let recorder: ShortcutRecorder

    var body: some View {
        let recording = recorder.owner == owner
        HStack(spacing: 4) {
            Button {
                if !recording { recorder.start(owner) }
            } label: {
                Text(recording ? recorder.hint ?? "Press keys…" : preset.shortcut?.display ?? "Record shortcut")
                    .foregroundStyle(recording || preset.shortcut == nil ? .secondary : .primary)
                    .frame(width: 112)
            }
            .help(recording ? "Esc or a click elsewhere cancels, Delete removes the shortcut" : "Record a shortcut")
            .accessibilityLabel("Shortcut for \(preset.name)")
            .accessibilityValue(recording ? "Recording" : preset.shortcut?.display ?? "None")
            Button { recorder.clear(owner) } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .opacity(preset.shortcut == nil || recording ? 0 : 1)
            .disabled(preset.shortcut == nil || recording)
            .help("Remove the shortcut")
            .accessibilityLabel("Remove the shortcut for \(preset.name)")
        }
    }
}

struct GeneralPane: View {
    let model: AppModel

    var body: some View {
        Form {
            Section {
                Toggle("Launch at login", isOn: Binding(get: { model.launchAtLogin }, set: { model.setLaunchAtLogin($0) }))
            } footer: {
                if let notice = model.loginNotice {
                    Text(notice).footnote()
                }
            }
            Section {
                Toggle("Brightness keys change the monitor under the pointer",
                       isOn: Binding(get: { model.brightnessKeys }, set: { model.setBrightnessKeys($0) }))
                if model.keysNeedPermission {
                    LabeledContent("Allow dispeek in Accessibility settings.") {
                        Button("Open Settings…") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                        }
                    }
                }
            } footer: {
                Text("Option-Shift takes smaller steps. On the built-in display, and on monitors that don't answer, the keys work as before.")
                    .footnote()
            }
            Section {
                LabeledContent("Welcome") {
                    Button("Show Welcome") { WelcomeWindow.show(model: model) }
                }
                LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev")
            } footer: {
                Text("If a monitor misbehaves, hold Shift while dispeek starts. Brightness and contrast commands then stay off until you start it again.")
                    .footnote()
            }
        }
        // Both can also be changed in System Settings.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.refreshLogin()
            model.updateKeys()
        }
    }
}
