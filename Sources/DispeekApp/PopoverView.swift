import AppKit
import DispeekCore
import SwiftUI

// From the edge of a header bar or row to its content; lines outside rows use it too, so everything lines up.
private let inset: CGFloat = 8

struct PopoverView: View {
    let model: AppModel
    // False while closed, so nothing inside keeps updating in the background.
    let visible: Bool
    var initiallyExpanded = false
    var openSettings: @MainActor () -> Void = {}
    var onResize: ((CGFloat) -> Void)?

    var body: some View {
        if visible {
            VStack(alignment: .leading, spacing: 12) {
                BuiltInSection(model: model)
                if model.displays.isEmpty {
                    EmptyState()
                }
                ForEach(model.displays) { state in
                    DisplaySection(state: state, model: model, expanded: initiallyExpanded)
                }
                VStack(spacing: 6) {
                    Divider()
                    LoginRow(model: model)
                    Button { openSettings() } label: {
                        HStack(spacing: 8) {
                            Symbol("gearshape")
                            Text("Settings…")
                        }
                    }
                    .buttonStyle(RowStyle())
                    .keyboardShortcut(",")
                    Button { NSApp.terminate(nil) } label: {
                        HStack(spacing: 8) {
                            Symbol("power")
                            Text("Quit dispeek")
                        }
                    }
                    .buttonStyle(RowStyle())
                    .keyboardShortcut("q")
                }
            }
            .padding(14)
            .frame(width: 320)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { onResize?($0) }
            // Keeps the content at the top while the popover animates to a new height.
            .frame(maxHeight: .infinity, alignment: .top)
        } else {
            Color.clear.frame(width: 320, height: 1)
        }
    }
}

private struct LoginRow: View {
    let model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            SwitchRow(title: "Launch at login", symbol: "play.circle", isOn: model.launchAtLogin) { model.setLaunchAtLogin($0) }
            if let notice = model.loginNotice {
                Note(notice)
            }
        }
    }
}

private struct BuiltInSection: View {
    let model: AppModel

    var body: some View {
        if let builtIn = model.builtIn {
            VStack(alignment: .leading, spacing: 8) {
                HeaderBar(symbol: "laptopcomputer", name: "Built-in display")
                LevelSlider(display: "Built-in display", title: "Brightness", symbol: "sun.max", value: Double(builtIn.brightness) * 100) {
                    model.setBuiltInBrightness(Float($0 / 100))
                }
            }
        }
    }
}

// Its own view, so a drag doesn't redraw the rest of the section.
private struct MonitorSliders: View {
    let controls: MonitorControls
    let model: AppModel
    let display: ExternalDisplay

    var body: some View {
        let id = display.id
        switch controls.ddc {
        case .unknown:
            EmptyView()
        case .off:
            Note("Brightness control is off (Shift was held at launch).")
        case .noReply:
            Note("This monitor doesn't answer brightness commands on this connection.")
        case .ok:
            if let brightness = controls.brightness {
                LevelSlider(display: display.name, title: "Brightness", symbol: "sun.max", value: brightness, marker: CombinedBrightness.split) {
                    model.setBrightness($0, on: id)
                } dragging: {
                    model.setDragging($0, .brightness, on: id)
                }
            } else if controls.brightnessUnsupported {
                Note("This monitor doesn't support brightness over this connection.")
            } else {
                Note("This monitor doesn't answer brightness commands on this connection.")
            }
            if let contrast = controls.contrast {
                LevelSlider(display: display.name, title: "Contrast", symbol: "circle.lefthalf.filled", value: Double(contrast)) {
                    model.setContrast(Int($0.rounded()), on: id)
                } dragging: {
                    model.setDragging($0, .contrast, on: id)
                }
            }
        }
    }
}

// Applies while it's dragged. Values are 0…100.
private struct LevelSlider: View {
    let display: String
    let title: String
    let symbol: String
    let value: Double
    var marker: Double?
    let change: @MainActor (Double) -> Void
    var dragging: @MainActor (Bool) -> Void = { _ in }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let percent = Int(value.rounded())
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(title)
                    .foregroundStyle(.secondary)
                Spacer(minLength: 12)
                Text("\(percent) %")
                    .monospacedDigit()
                    .contentTransition(.numericText(value: Double(percent)))
                    .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: percent)
            }
            .font(.subheadline)
            .accessibilityHidden(true)
            HStack(spacing: 8) {
                Symbol(symbol)
                Slider(value: Binding(get: { value }, set: { change($0) }), in: 0...100) { dragging($0) }
                    .tint(.primary)
                    .background { if let marker { TrackMarker(position: marker / 100) } }
                    .accessibilityLabel("\(display) \(title.lowercased())")
                    .accessibilityValue("\(percent) percent")
            }
        }
        .padding(.horizontal, inset)
    }
}

// Where the backlight ends and dimming starts: a tick under the track, behind the native slider.
private struct TrackMarker: View {
    let position: Double
    private let knobWidth: CGFloat = 20

    var body: some View {
        GeometryReader { area in
            Capsule()
                .fill(.secondary)
                .frame(width: 2, height: 4)
                // Room for the pointer below the slider, which covers the tick itself.
                .frame(width: 16, height: 12, alignment: .top)
                .contentShape(.rect)
                .help("Below this mark the picture is dimmed")
                .position(x: knobWidth / 2 + (area.size.width - knobWidth) * position, y: area.size.height + 3)
        }
        .accessibilityHidden(true)
    }
}

private struct DisplaySection: View {
    let state: DisplayState
    let model: AppModel
    @State private var expanded: Bool
    @State private var dragging = false
    // The knob's stop while the user moves it; nil shows the display's real mode.
    @State private var preview: Double?
    @State private var pendingSwitch: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(state: DisplayState, model: AppModel, expanded: Bool) {
        self.state = state
        self.model = model
        _expanded = State(initialValue: expanded)
    }

    private var rollAnimation: Animation? { reduceMotion ? nil : .snappy(duration: 0.2) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HeaderBar(symbol: "display", name: state.display.name)
            VStack(alignment: .leading, spacing: 10) {
                MonitorSliders(controls: state.controls, model: model, display: state.display)
                resolution(stops: state.catalog.sizeOptions(favorites: state.sizes, showAll: false))
                if let current = state.catalog.current {
                    refreshRate(current)
                }
                PresetList(state: state, model: model)
                if let notice = state.notice {
                    Note(notice)
                }
                if model.betterDisplayRunning {
                    Note("BetterDisplay is running too. Quit it before you rely on dispeek (see the README).")
                }
                VStack(spacing: 0) {
                    chevron
                    // Clipped, so the details slide out from under the chevron instead of fading over the rows below.
                    VStack {
                        if expanded {
                            details
                                .padding(.top, 10)
                                .transition(.move(edge: .top).combined(with: .opacity))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .clipped()
                }
            }
        }
        .onDisappear { pendingSwitch?.cancel() }
    }

    @ViewBuilder
    private func resolution(stops: [SizeOption]) -> some View {
        let previewed = preview.map { Int($0.rounded()) }.flatMap { stops.indices.contains($0) ? stops[$0] : nil }
        let size = previewed?.size ?? state.catalog.current?.size
        let hidpi = previewed?.hidpi ?? state.catalog.current?.isHiDPI ?? false
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("Resolution")
                    .foregroundStyle(.secondary)
                Spacer(minLength: 12)
                if let size {
                    let text = size.shown + (hidpi ? " HiDPI" : "")
                    Text(text)
                        .monospacedDigit()
                        .contentTransition(.numericText(value: Double(size.width)))
                        .animation(rollAnimation, value: text)
                }
            }
            .font(.subheadline)
            .padding(.horizontal, inset)
            if stops.count > 1, let index = stops.firstIndex(where: \.isCurrent) {
                HStack(spacing: 8) {
                    Symbol("arrow.up.left.and.arrow.down.right")
                    Slider(value: knobPosition(current: index, stops: stops), in: 0...Double(stops.count - 1), step: 1) { editing in
                        if editing {
                            dragging = true
                            pendingSwitch?.cancel()
                        } else {
                            switchSoon(stops, after: .zero)
                        }
                    }
                    .tint(.primary)
                    .accessibilityLabel("Resolution")
                    .accessibilityValue(size.map { $0.spoken + (hidpi ? ", HiDPI" : "") } ?? "")
                }
                .padding(.horizontal, inset)
            }
        }
    }

    private func knobPosition(current index: Int, stops: [SizeOption]) -> Binding<Double> {
        Binding(
            get: { preview ?? Double(index) },
            set: { value in
                preview = value
                // Arrow keys and VoiceOver switch once the steps pause, so holding a key switches once.
                if !dragging { switchSoon(stops, after: Self.stepPause) }
            })
    }

    // Longer than the usual key-repeat delay.
    private static let stepPause: Duration = .milliseconds(500)

    // Runs a turn later at the soonest, so a value that arrives right after the release still counts as part of the drag.
    private func switchSoon(_ stops: [SizeOption], after delay: Duration) {
        pendingSwitch?.cancel()
        pendingSwitch = Task {
            if delay > .zero { try? await Task.sleep(for: delay) }
            guard !Task.isCancelled else { return }
            dragging = false
            guard let preview else { return }
            self.preview = nil
            let index = Int(preview.rounded())
            guard stops.indices.contains(index), !stops[index].isCurrent else { return }
            model.select(stops[index], on: state.id)
        }
    }

    private func refreshRate(_ current: DisplayModeInfo) -> some View {
        HStack(spacing: 8) {
            Symbol("arrow.triangle.2.circlepath")
            Text("Refresh rate")
                .foregroundStyle(.secondary)
            Spacer(minLength: 12)
            Menu {
                Picker("Refresh rate", selection: Binding(get: { current.rate }, set: { model.select(rate: $0, on: state.id) })) {
                    ForEach(state.catalog.rates(for: current.size, hidpi: current.isHiDPI), id: \.self) { rate in
                        Text(rate.description).tag(rate)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: {
                HStack(spacing: 4) {
                    Text(current.rate.description)
                        .monospacedDigit()
                        .contentTransition(.numericText(value: current.rate.hz))
                    Image(systemName: "chevron.down")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .animation(rollAnimation, value: current.rate)
                .contentShape(.rect)
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel("Refresh rate")
            .accessibilityValue(current.rate.description)
        }
        .font(.subheadline)
        .padding(.horizontal, inset)
    }

    private var chevron: some View {
        Button {
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) { expanded.toggle() }
        } label: {
            Image(systemName: "chevron.compact.down")
                .font(.title3)
                .foregroundStyle(.secondary)
                .rotationEffect(.degrees(expanded ? 180 : 0))
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(RowStyle(height: 18))
        .accessibilityLabel(expanded ? "Show less" : "Show more")
        .help(expanded ? "Show less" : "Show more")
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 6) {
            SizeList(options: state.catalog.sizeOptions(favorites: state.sizes, showAll: state.settings.showAllSizes),
                     showAll: state.settings.showAllSizes) { model.select($0, on: state.id) }
            hidpi
            VStack(spacing: 0) {
                SwitchRow(title: "Show all sizes", isOn: state.settings.showAllSizes) {
                    model.setShowAllSizes($0, on: state.id)
                }
                // With nothing saved there's nothing to keep, so it only shows on with a saved mode.
                SwitchRow(title: "Keep this mode after replug and sleep",
                          isOn: state.settings.keepMode && state.settings.savedMode != nil) {
                    model.setKeepMode($0, on: state.id)
                }
            }
        }
    }

    private var hidpi: some View {
        let ours = state.hidpiIsOurs
        return VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("HiDPI sizes")
                Spacer(minLength: 12)
                Text(state.hidpiStatus)
                    .foregroundStyle(.secondary)
            }
            .frame(minHeight: 24)
            .padding(.horizontal, inset)
            .accessibilityElement(children: .combine)
            if let warning = state.hidpiWarning {
                Note(warning)
                    .padding(.bottom, 4)
            }
            Button {
                if ours { model.removeHiDPI(on: state.id) } else { model.installHiDPI(on: state.id) }
            } label: {
                HStack(spacing: 8) {
                    Symbol(ours ? "minus.circle" : "plus.circle")
                    Text(ours ? "Remove HiDPI sizes" : "Add HiDPI sizes")
                }
            }
            .buttonStyle(RowStyle())
            .disabled(model.overrideRunning)
        }
    }
}

// Its own view, so a drag doesn't redraw the rest of the section.
private struct PresetList: View {
    let state: DisplayState
    let model: AppModel

    var body: some View {
        let presets = state.presets
        if !presets.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text("Presets")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, inset)
                    .accessibilityAddTraits(.isHeader)
                ForEach(presets) { preset in
                    let summary = preset.summary(\.shown)
                    CheckRow(title: preset.name, detail: preset.sizeText(\.shown) ?? summary, checked: state.isActive(preset)) {
                        model.apply(preset, on: state.id)
                    }
                    .help(summary)
                    .accessibilityLabel("\(preset.name), \(preset.summary(\.spoken))")
                }
            }
        }
    }
}

private struct CheckRow: View {
    static let height: CGFloat = 24
    let title: String
    let detail: String
    let checked: Bool
    let action: @MainActor () -> Void

    var body: some View {
        Button { action() } label: {
            HStack(spacing: 8) {
                Image(systemName: "checkmark")
                    .fontWeight(.semibold)
                    .frame(width: 20)
                    .opacity(checked ? 1 : 0)
                Text(title)
                    .layoutPriority(1)
                Spacer(minLength: 12)
                Text(detail)
                    .foregroundStyle(.secondary)
            }
            .monospacedDigit()
            .lineLimit(1)
        }
        .buttonStyle(RowStyle(height: Self.height))
        .accessibilityAddTraits(checked ? .isSelected : [])
    }
}

private struct SizeList: View {
    let options: [SizeOption]
    let showAll: Bool
    let select: (SizeOption) -> Void

    var body: some View {
        let current = options.first(where: \.isCurrent)?.id
        ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(options) { option in
                        CheckRow(title: option.size.shown, detail: option.hidpi ? "HiDPI" : option.isNative ? "native" : "",
                                 checked: option.isCurrent) { select(option) }
                            .accessibilityLabel(option.size.spoken + (option.hidpi ? ", HiDPI" : option.isNative ? ", native" : ""))
                            .id(option.id)
                    }
                }
            }
            .frame(height: min(CGFloat(options.count) * CheckRow.height, 260))
            .scrollBounceBehavior(.basedOnSize)
            .onAppear { if let current { proxy.scrollTo(current, anchor: .center) } }
            .onChange(of: showAll) { if let current { proxy.scrollTo(current, anchor: .center) } }
        }
    }
}

private struct HeaderBar: View {
    let symbol: String
    let name: String

    var body: some View {
        HStack(spacing: 8) {
            Symbol(symbol)
            Text(name)
                .font(.headline)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .padding(.horizontal, inset)
        .frame(height: 34)
        .background {
            let bar = RoundedRectangle(cornerRadius: 14, style: .continuous)
            bar.fill(.quaternary)
                .overlay {
                    bar.strokeBorder(LinearGradient(colors: [Color(nsColor: .highlightColor).opacity(0.5), Color(nsColor: .separatorColor)],
                                                    startPoint: .top, endPoint: .bottom), lineWidth: 1)
                }
        }
    }
}

private struct Note: View {
    let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, inset)
    }
}

// The whole row flips the switch.
private struct SwitchRow: View {
    let title: String
    var symbol: String?
    let isOn: Bool
    let change: @MainActor (Bool) -> Void

    var body: some View {
        Button { change(!isOn) } label: {
            HStack(spacing: 0) {
                if let symbol {
                    Symbol(symbol)
                        .padding(.trailing, 8)
                }
                Text(title)
                    .layoutPriority(1)
                Spacer(minLength: 8)
                Toggle(title, isOn: Binding(get: { isOn }, set: { change($0) }))
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                    .labelsHidden()
                    .accessibilityHidden(true)
            }
        }
        .buttonStyle(RowStyle())
        .accessibilityLabel(title)
        .accessibilityValue(isOn ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }
}

private struct EmptyState: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "display")
                .font(.largeTitle.weight(.light))
                .foregroundStyle(.secondary)
            Text("No external display connected")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
    }
}

// Symbols share one column, so the labels next to them line up.
private struct Symbol: View {
    let name: String

    init(_ name: String) {
        self.name = name
    }

    var body: some View {
        Image(systemName: name)
            .foregroundStyle(.secondary)
            .frame(width: 20)
            .accessibilityHidden(true)
    }
}

private struct RowStyle: ButtonStyle {
    var height: CGFloat = 24

    func makeBody(configuration: Configuration) -> some View {
        Row(configuration: configuration, height: height)
    }

    private struct Row: View {
        let configuration: Configuration
        let height: CGFloat
        @State private var hovering = false

        var body: some View {
            configuration.label
                .padding(.horizontal, inset)
                .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
                .contentShape(.rect)
                .background(configuration.isPressed ? AnyShapeStyle(.quaternary) : hovering ? AnyShapeStyle(.quinary) : AnyShapeStyle(.clear),
                            in: .rect(cornerRadius: 8))
                .onHover { hovering = $0 }
        }
    }
}

extension DisplayState {
    var hidpiIsOurs: Bool { if case .ours = hidpi { true } else { false } }
    var hidpiStatus: String { hidpi == .none ? "None" : hidpiActive ? "Active" : "Not active yet" }
    var hidpiWarning: String? {
        if case .foreign = hidpi { "Set up by another app. Adding replaces it and keeps a backup." } else { nil }
    }
}

extension LogicalSize {
    var shown: String { "\(width) × \(height)" }
    var spoken: String { "\(width) by \(height)" }
}
