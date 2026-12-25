import SwiftUI
import JellyCore

/// The 10-band equalizer as a macOS panel: a popover from the player bar, or a sheet from Settings.
struct MacEqualizerView: View {
    let streaming: StreamingSettingsModel
    var onDone: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header
            Divider().overlay(Theme.line)
            presetRow
            bandGrid
            preampRow
        }
        .padding(22)
        .frame(width: 560)
        .ephyrioTheme()
    }

    private var header: some View {
        HStack(spacing: 14) {
            Text(L10n.text("Equalizer"))
                .font(.title3.bold())
            Spacer()
            Toggle(L10n.text("Enable Equalizer"), isOn: Binding(
                get: { streaming.equalizer.isEnabled },
                set: { enabled in update { $0.isEnabled = enabled } }
            ))
            .toggleStyle(.switch)
            .tint(Theme.accent)
            .accessibilityIdentifier("mac.equalizer.toggle")
            Button(L10n.text("Reset"), action: reset)
                .disabled(streaming.equalizer.isEffectivelyFlat)
                .accessibilityIdentifier("mac.equalizer.reset")
            if let onDone {
                Button(L10n.text("Done"), action: onDone)
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("mac.equalizer.done")
            }
        }
    }

    private var presetRow: some View {
        Picker(L10n.text("Preset"), selection: Binding(
            get: { streaming.equalizer.preset },
            set: { select($0) }
        )) {
            ForEach(EqualizerPreset.allCases) { preset in
                Text(preset.displayName).tag(preset)
            }
        }
        .pickerStyle(.menu)
        .accessibilityLabel(L10n.text("Preset"))
        .accessibilityValue(streaming.equalizer.preset.displayName)
        .accessibilityIdentifier("mac.equalizer.preset")
    }

    private var bandGrid: some View {
        HStack(spacing: 10) {
            ForEach(0..<EqualizerSettings.bandCount, id: \.self) { index in
                MacVerticalBandSlider(bandIndex: index, gain: bandBinding(index))
                    .frame(maxWidth: .infinity)
            }
        }
        .opacity(streaming.equalizer.isEnabled ? 1 : 0.45)
    }

    private var preampRow: some View {
        HStack(spacing: 12) {
            Text(L10n.text("Preamp"))
                .font(.callout.weight(.semibold))
            Slider(value: Binding(
                get: { streaming.equalizer.preampDB },
                set: { value in update { $0.setPreamp(value); $0.isEnabled = true } }
            ), in: EqualizerSettings.minGainDB...EqualizerSettings.maxGainDB, step: 0.5)
            .tint(Theme.accent)
            .accessibilityLabel(L10n.text("Preamp"))
            .accessibilityValue(EqualizerCopy.formatDB(streaming.equalizer.preampDB))
            .accessibilityIdentifier("mac.equalizer.preamp")
            Text(EqualizerCopy.formatDB(streaming.equalizer.preampDB))
                .font(.callout.monospacedDigit())
                .foregroundStyle(Theme.accent)
                .frame(width: 64, alignment: .trailing)
        }
        .opacity(streaming.equalizer.isEnabled ? 1 : 0.45)
    }

    private func bandBinding(_ index: Int) -> Binding<Double> {
        Binding(
            get: {
                let gains = streaming.equalizer.bandGainsDB
                return gains.indices.contains(index) ? gains[index] : 0
            },
            set: { newValue in
                update { $0.setBand(index, gainDB: newValue); $0.isEnabled = true }
            }
        )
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

    private func reset() {
        update { $0.reset() }
    }
}

private struct MacVerticalBandSlider: View {
    let bandIndex: Int
    @Binding var gain: Double

    private let trackHeight: CGFloat = 190
    private let thumbInset: CGFloat = 8

    var body: some View {
        VStack(spacing: 6) {
            Text(EqualizerCopy.compactDB(gain))
                .font(.caption.monospacedDigit())
                .foregroundStyle(gain == 0 ? Theme.muted : Theme.text)
                .lineLimit(1)
            GeometryReader { geo in
                let height = geo.size.height
                let midY = height / 2
                let usable = max(midY - thumbInset, 1)
                let y = midY - CGFloat(gain / EqualizerSettings.maxGainDB) * usable
                ZStack {
                    Capsule()
                        .fill(Theme.line)
                        .frame(width: 4, height: height)
                    Rectangle()
                        .fill(Theme.muted.opacity(0.55))
                        .frame(width: 14, height: 1.5)
                        .position(x: geo.size.width / 2, y: midY)
                    Capsule()
                        .fill(Theme.accent)
                        .frame(width: 4, height: max(abs(midY - y), 1))
                        .position(x: geo.size.width / 2, y: (midY + y) / 2)
                    Circle()
                        .fill(Theme.text)
                        .frame(width: 12, height: 12)
                        .overlay { Circle().strokeBorder(Theme.accent, lineWidth: 2) }
                        .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                        .position(x: geo.size.width / 2, y: y)
                }
                .frame(width: geo.size.width, height: height)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let db = Double((midY - value.location.y) / usable) * EqualizerSettings.maxGainDB
                            gain = min(max(db, EqualizerSettings.minGainDB), EqualizerSettings.maxGainDB).rounded()
                        }
                )
                .simultaneousGesture(TapGesture(count: 2).onEnded { gain = 0 })
            }
            .frame(height: trackHeight)
            Text(EqualizerSettings.bandLabels[bandIndex])
                .font(.caption2.weight(.medium))
                .foregroundStyle(Theme.muted)
                .lineLimit(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.text("\(EqualizerSettings.bandLabels[bandIndex]) Hz"))
        .accessibilityValue(EqualizerCopy.formatDB(gain))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: gain = min(gain + 1, EqualizerSettings.maxGainDB)
            case .decrement: gain = max(gain - 1, EqualizerSettings.minGainDB)
            @unknown default: break
            }
        }
        .accessibilityIdentifier("mac.equalizer.band.\(bandIndex)")
    }
}
