import SwiftUI
import JellyCore

/// The 10-band equalizer on the big screen: a preset picker plus band columns adjusted through Select-to-edit mode.
struct TVEqualizerView: View {
    let streaming: StreamingSettingsModel
    let close: () -> Void

    @State private var editingBand: Int? = nil
    @State private var showsPresets = false
    @FocusState private var focus: FocusTarget?

    private enum FocusTarget: Hashable {
        case enable, preset, reset, done
        case band(Int)
        case preampDown, preampUp
    }

    private var eq: EqualizerSettings { streaming.equalizer }

    var body: some View {
        VStack(spacing: 18) {
            header
            bandGrid
            footer
        }
        .padding(.vertical, 32)
        .frame(minWidth: 1480, maxWidth: 1480, minHeight: 760, maxHeight: 760)
        .ephyrioTheme()
        .onAppear { focus = .preset }
        .sheet(isPresented: $showsPresets, onDismiss: { focus = .preset }) {
            TVEqualizerPresetSheet(
                selected: eq.preset,
                onSelect: {
                    select($0)
                    showsPresets = false
                },
                close: { showsPresets = false }
            )
        }
        .onExitCommand {
            if editingBand != nil {
                editingBand = nil
            } else {
                close()
            }
        }
    }

    private var header: some View {
        VStack(spacing: 16) {
            HStack {
                Text(L10n.text("Equalizer"))
                    .font(.title2.bold())
                Spacer()
                Button(L10n.text("Done"), action: close)
                    .jellyCompactButton()
                    .disabled(editingBand != nil)
                    .focused($focus, equals: .done)
                    .accessibilityIdentifier("tv.eq.done")
            }
            HStack(spacing: 20) {
                Button {
                    update { $0.isEnabled.toggle() }
                } label: {
                    Text(eq.isEnabled ? L10n.text("On") : L10n.text("Off"))
                        .lineLimit(1)
                        .frame(minWidth: 110)
                }
                .buttonStyle(EphyrioFocusButtonStyle(emphasis: .compact, isActive: eq.isEnabled))
                .disabled(editingBand != nil)
                .focused($focus, equals: .enable)
                .accessibilityLabel(L10n.text("Enable Equalizer"))
                .accessibilityValue(eq.isEnabled ? L10n.text("On") : L10n.text("Off"))
                .accessibilityIdentifier("tv.eq.toggle")
                Button {
                    showsPresets = true
                } label: {
                    HStack(spacing: 10) {
                        Text(verbatim: "\(L10n.text("Preset")): \(eq.preset.displayName)")
                            .lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption.weight(.semibold))
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
                .buttonStyle(EphyrioFocusButtonStyle(emphasis: .compact, isActive: eq.isEnabled && eq.preset != .flat))
                .disabled(editingBand != nil)
                .focused($focus, equals: .preset)
                .accessibilityLabel(L10n.text("Preset"))
                .accessibilityValue(eq.preset.displayName)
                .accessibilityIdentifier("tv.eq.preset")
                Spacer()
                Button(L10n.text("Reset"), action: reset)
                    .jellyCompactButton()
                    .disabled(editingBand != nil || eq.isEffectivelyFlat)
                    .focused($focus, equals: .reset)
                    .accessibilityIdentifier("tv.eq.reset")
            }
        }
        .padding(.horizontal, 60)
    }

    private var bandGrid: some View {
        HStack(spacing: 16) {
            ForEach(0..<EqualizerSettings.bandCount, id: \.self) { index in
                bandColumn(index)
            }
        }
        .padding(.horizontal, 60)
    }

    private func bandColumn(_ index: Int) -> some View {
        let gain = eq.bandGainsDB.indices.contains(index) ? eq.bandGainsDB[index] : 0
        let isEditing = editingBand == index
        let isFocused = focus == .band(index)
        let chevronColor = isFocused ? Theme.onAccent : Theme.accent
        return Button {
            if isEditing {
                editingBand = nil
            } else {
                editingBand = index
                focus = .band(index)
            }
        } label: {
            VStack(spacing: 8) {
                Image(systemName: "chevron.up")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(chevronColor)
                    .frame(height: 10)
                    .opacity(isEditing ? 1 : 0)
                Text(EqualizerCopy.compactDB(gain))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(isFocused ? Theme.onAccent : (gain == 0 ? Theme.muted : Theme.text))
                GeometryReader { geo in
                    let height = geo.size.height
                    let midY = height / 2
                    let usable = max(midY - 10, 1)
                    let y = midY - CGFloat(gain / EqualizerSettings.maxGainDB) * usable
                    ZStack {
                        Capsule()
                            .fill(isFocused ? Theme.onAccent.opacity(0.25) : Theme.line)
                            .frame(width: 6, height: height)
                        Rectangle()
                            .fill((isFocused ? Theme.onAccent : Theme.muted).opacity(0.55))
                            .frame(width: 16, height: 1.5)
                            .position(x: geo.size.width / 2, y: midY)
                        Capsule()
                            .fill(isFocused ? Theme.onAccent : Theme.accent)
                            .frame(width: 6, height: max(abs(midY - y), 2))
                            .position(x: geo.size.width / 2, y: (midY + y) / 2)
                        Circle()
                            .fill(isFocused ? Theme.onAccent : Theme.text)
                            .frame(width: 18, height: 18)
                            .position(x: geo.size.width / 2, y: y)
                    }
                    .frame(width: geo.size.width, height: height)
                }
                .frame(height: 170)
                Text(EqualizerSettings.bandLabels[index])
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(isFocused ? Theme.onAccent : Theme.muted)
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(chevronColor)
                    .frame(height: 10)
                    .opacity(isEditing ? 1 : 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 12)
            .background(isFocused ? Theme.accent : Theme.ink3, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(isFocused ? Theme.text.opacity(0.28) : Theme.line,
                                  lineWidth: isEditing ? 3 : (isFocused ? 2 : 1.5))
            }
            .scaleEffect(isFocused ? 1.03 : 1.0)
            .shadow(color: isFocused ? Theme.accent.opacity(0.35) : .clear, radius: 14, y: 6)
            .animation(.easeOut(duration: 0.14), value: isFocused)
        }
        .buttonStyle(TVEqualizerBandButtonStyle())
        .frame(maxWidth: .infinity, minHeight: 280, maxHeight: 280)
        .disabled(editingBand != nil && !isEditing)
        .focused($focus, equals: .band(index))
        .onMoveCommand(perform: isEditing ? { direction in
            let current = eq.bandGainsDB.indices.contains(index) ? eq.bandGainsDB[index] : 0
            switch direction {
            case .up:
                if current < EqualizerSettings.maxGainDB { setBand(index, gainDB: current + 1) }
            case .down:
                if current > EqualizerSettings.minGainDB { setBand(index, gainDB: current - 1) }
            default:
                break
            }
        } : nil)
        .onPlayPauseCommand {
            if let idx = editingBand { setBand(idx, gainDB: 0) }
        }
        .accessibilityLabel(L10n.text("\(EqualizerSettings.bandLabels[index]) Hz"))
        .accessibilityValue(EqualizerCopy.formatDB(gain))
        .accessibilityIdentifier("tv.eq.band.\(index)")
    }

    private var footer: some View {
        VStack(spacing: 12) {
            Text(editingBand != nil
                 ? L10n.text("Use up and down to adjust gain. Press Select or Menu when done.")
                 : L10n.text("Select a band to adjust its gain."))
                .font(.footnote)
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
                .lineLimit(1)
                .frame(height: 30)
            HStack(spacing: 20) {
                Text(L10n.text("Preamp"))
                    .font(.headline)
                    .lineLimit(1)
                Button {
                    adjustPreamp(by: -1)
                } label: {
                    Text(L10n.text("-1 dB"))
                        .lineLimit(1)
                }
                .jellyCompactButton()
                .disabled(editingBand != nil)
                .focused($focus, equals: .preampDown)
                .accessibilityIdentifier("tv.eq.preamp.down")
                Text(EqualizerCopy.formatDB(eq.preampDB))
                    .font(.title3.monospacedDigit())
                    .foregroundStyle(Theme.accent)
                    .lineLimit(1)
                    .frame(minWidth: 100)
                    .accessibilityIdentifier("tv.eq.preamp.value")
                Button {
                    adjustPreamp(by: 1)
                } label: {
                    Text(L10n.text("+1 dB"))
                        .lineLimit(1)
                }
                .jellyCompactButton()
                .disabled(editingBand != nil)
                .focused($focus, equals: .preampUp)
                .accessibilityIdentifier("tv.eq.preamp.up")
            }
            .frame(height: 48)
            .opacity(eq.isEnabled ? 1 : 0.6)
        }
        .padding(.horizontal, 60)
    }

    private func update(_ change: (inout EqualizerSettings) -> Void) {
        var updated = streaming.equalizer
        change(&updated)
        streaming.setEqualizer(updated)
    }

    private func select(_ preset: EqualizerPreset) {
        update {
            $0.applyPreset(preset)
            if preset != .flat { $0.isEnabled = true }
        }
    }

    private func setBand(_ index: Int, gainDB: Double) {
        update {
            $0.setBand(index, gainDB: gainDB)
            $0.isEnabled = true
        }
    }

    private func adjustPreamp(by delta: Double) {
        update {
            let value = $0.preampDB + delta
            $0.setPreamp(value)
            $0.isEnabled = true
        }
    }

    private func reset() {
        update { $0.reset() }
    }
}

private struct TVEqualizerPresetSheet: View {
    let selected: EqualizerPreset
    let onSelect: (EqualizerPreset) -> Void
    let close: () -> Void

    var body: some View {
        VStack(spacing: 28) {
            Text(L10n.text("Preset")).font(.title2.bold())
            ScrollView {
                VStack(spacing: 14) {
                    ForEach(EqualizerPreset.allCases) { preset in
                        let isSelected = selected == preset
                        Button {
                            onSelect(preset)
                        } label: {
                            HStack {
                                Text(preset.displayName)
                                Spacer()
                                if isSelected {
                                    Image(systemName: "checkmark").fontWeight(.bold)
                                }
                            }
                        }
                        .jellyRowButton(isActive: isSelected)
                        .accessibilityIdentifier("tv.eq.preset.\(preset.rawValue)")
                    }
                }
                .padding(.horizontal, 70)
                .padding(.vertical, 16)
            }
            Button(L10n.text("Done"), action: close)
                .jellySecondaryButton()
        }
        .padding(48)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ephyrioTheme()
        .onExitCommand(perform: close)
    }
}

private struct TVEqualizerBandButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.9 : 1)
    }
}
