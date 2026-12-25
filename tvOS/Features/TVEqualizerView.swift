import SwiftUI
import JellyCore

/// The 10-band equalizer on the big screen: focusable preset pills and columns driven by up/down on the Siri Remote.
struct TVEqualizerView: View {
    let streaming: StreamingSettingsModel
    let close: () -> Void

    @FocusState private var focus: FocusTarget?

    private enum FocusTarget: Hashable {
        case enable, reset, done
        case preset(String)
        case band(Int)
        case preampDown, preampUp
    }

    private var eq: EqualizerSettings { streaming.equalizer }

    var body: some View {
        VStack(spacing: 18) {
            header
                .padding(.horizontal, 60)
            presetBar
            bandGrid
            footer
                .padding(.horizontal, 60)
        }
        .padding(.vertical, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ephyrioTheme()
        .onAppear { focus = .preset(eq.preset.rawValue) }
        .onExitCommand(perform: close)
    }

    private var header: some View {
        HStack(spacing: 20) {
            Text(L10n.text("Equalizer"))
                .font(.title2.bold())
            Spacer()
            Button {
                update { $0.isEnabled.toggle() }
            } label: {
                Text(eq.isEnabled ? L10n.text("On") : L10n.text("Off"))
            }
            .buttonStyle(EphyrioFocusButtonStyle(emphasis: .compact, isActive: eq.isEnabled))
            .focused($focus, equals: .enable)
            .accessibilityLabel(L10n.text("Enable Equalizer"))
            .accessibilityValue(eq.isEnabled ? L10n.text("On") : L10n.text("Off"))
            .accessibilityIdentifier("tv.eq.toggle")
            Button(L10n.text("Reset"), action: reset)
                .jellyCompactButton()
                .disabled(eq.isEffectivelyFlat)
                .focused($focus, equals: .reset)
                .accessibilityIdentifier("tv.eq.reset")
            Button(L10n.text("Done"), action: close)
                .jellySecondaryButton()
                .focused($focus, equals: .done)
                .accessibilityIdentifier("tv.eq.done")
        }
    }

    private var presetBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(EqualizerPreset.allCases) { preset in
                    Button {
                        select(preset)
                    } label: {
                        Text(preset.displayName)
                    }
                    .buttonStyle(EphyrioFocusButtonStyle(emphasis: .compact, isActive: eq.preset == preset))
                    .focused($focus, equals: .preset(preset.rawValue))
                    .accessibilityIdentifier("tv.eq.preset.\(preset.rawValue)")
                }
            }
            .padding(.horizontal, 60)
            .padding(.vertical, 8)
        }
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
        let isFocused = focus == .band(index)
        return Button {
            setBand(index, gainDB: 0)
        } label: {
            VStack(spacing: 8) {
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
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 12)
            .background(isFocused ? Theme.accent : Theme.ink3, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(isFocused ? Theme.text.opacity(0.28) : Theme.line, lineWidth: isFocused ? 2 : 1.5)
            }
            .scaleEffect(isFocused ? 1.03 : 1.0)
            .shadow(color: isFocused ? Theme.accent.opacity(0.35) : .clear, radius: 14, y: 6)
            .animation(.easeOut(duration: 0.14), value: isFocused)
        }
        .buttonStyle(TVEqualizerBandButtonStyle())
        .focused($focus, equals: .band(index))
        .onMoveCommand { direction in
            switch direction {
            case .up:
                if gain < EqualizerSettings.maxGainDB { setBand(index, gainDB: gain + 1) }
                else { focus = .preset(eq.preset.rawValue) }
            case .down:
                if gain > EqualizerSettings.minGainDB { setBand(index, gainDB: gain - 1) }
                else { focus = .preampDown }
            case .left:
                if index > 0 { focus = .band(index - 1) }
            case .right:
                if index < EqualizerSettings.bandCount - 1 { focus = .band(index + 1) }
            default:
                break
            }
        }
        .accessibilityLabel(L10n.text("\(EqualizerSettings.bandLabels[index]) Hz"))
        .accessibilityValue(EqualizerCopy.formatDB(gain))
        .accessibilityIdentifier("tv.eq.band.\(index)")
    }

    private var footer: some View {
        VStack(spacing: 12) {
            Text(L10n.text("Use up and down to adjust each band. Press Select to reset a band."))
                .font(.footnote)
                .foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
            HStack(spacing: 20) {
                Text(L10n.text("Preamp"))
                    .font(.headline)
                Button {
                    adjustPreamp(by: -1)
                } label: {
                    Text(L10n.text("-1 dB"))
                }
                .jellyCompactButton()
                .focused($focus, equals: .preampDown)
                .accessibilityIdentifier("tv.eq.preamp.down")
                Text(EqualizerCopy.formatDB(eq.preampDB))
                    .font(.title3.monospacedDigit())
                    .foregroundStyle(Theme.accent)
                    .frame(minWidth: 100)
                    .accessibilityIdentifier("tv.eq.preamp.value")
                Button {
                    adjustPreamp(by: 1)
                } label: {
                    Text(L10n.text("+1 dB"))
                }
                .jellyCompactButton()
                .focused($focus, equals: .preampUp)
                .accessibilityIdentifier("tv.eq.preamp.up")
            }
            .opacity(eq.isEnabled ? 1 : 0.6)
        }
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

private struct TVEqualizerBandButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.9 : 1)
    }
}
