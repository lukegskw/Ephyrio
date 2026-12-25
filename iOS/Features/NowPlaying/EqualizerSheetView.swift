import SwiftUI
import JellyCore

/// The 10-band graphic equalizer, opened from Now Playing or Settings. Every change applies live to the engine.
struct EqualizerSheetView: View {
    let streaming: StreamingSettingsModel
    let close: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    enableCard
                    presetCard
                    bandCard
                    preampCard
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }
            .background(Theme.ink.ignoresSafeArea())
            .navigationTitle(L10n.text("Equalizer"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Theme.ink2, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(L10n.text("Reset"), action: reset)
                        .disabled(streaming.equalizer.isEffectivelyFlat)
                        .accessibilityIdentifier("eq.reset")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(L10n.text("Done"), action: close)
                        .fontWeight(.semibold)
                        .accessibilityIdentifier("eq.done")
                }
            }
        }
    }

    private var enableCard: some View {
        card {
            Toggle(L10n.text("Enable Equalizer"), isOn: Binding(
                get: { streaming.equalizer.isEnabled },
                set: { enabled in update { $0.isEnabled = enabled } }
            ))
            .tint(Theme.accent)
            .accessibilityIdentifier("eq.toggle")
        }
    }

    private var presetCard: some View {
        card {
            VStack(alignment: .leading, spacing: 10) {
                Text(L10n.text("Preset"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.muted)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(EqualizerPreset.allCases) { preset in
                            let selected = streaming.equalizer.preset == preset
                            Button {
                                select(preset)
                            } label: {
                                Text(preset.displayName)
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(selected ? Theme.onAccent : Theme.text)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(selected ? Theme.accent : Theme.ink3, in: Capsule())
                                    .overlay { Capsule().strokeBorder(selected ? Theme.accent : Theme.line, lineWidth: 1) }
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selected ? .isSelected : [])
                            .accessibilityIdentifier("eq.preset.\(preset.rawValue)")
                        }
                    }
                }
            }
        }
    }

    private var bandCard: some View {
        card {
            HStack(spacing: 4) {
                ForEach(0..<EqualizerSettings.bandCount, id: \.self) { index in
                    VerticalBandSlider(bandIndex: index, gain: bandBinding(index))
                        .frame(maxWidth: 48)
                }
            }
            .frame(maxWidth: .infinity)
            .opacity(streaming.equalizer.isEnabled ? 1 : 0.45)
        }
    }

    private var preampCard: some View {
        card {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(L10n.text("Preamp"))
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(EqualizerCopy.formatDB(streaming.equalizer.preampDB))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(Theme.accent)
                }
                Slider(value: Binding(
                    get: { streaming.equalizer.preampDB },
                    set: { value in update { $0.setPreamp(value); $0.isEnabled = true } }
                ), in: EqualizerSettings.minGainDB...EqualizerSettings.maxGainDB, step: 0.5)
                .tint(Theme.accent)
                .accessibilityLabel(L10n.text("Preamp"))
                .accessibilityValue(EqualizerCopy.formatDB(streaming.equalizer.preampDB))
                .accessibilityIdentifier("eq.preamp")
            }
            .opacity(streaming.equalizer.isEnabled ? 1 : 0.45)
        }
    }

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.ink2, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Theme.line, lineWidth: 1)
            }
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

private struct VerticalBandSlider: View {
    let bandIndex: Int
    @Binding var gain: Double

    private let trackHeight: CGFloat = 170
    private let thumbInset: CGFloat = 10

    var body: some View {
        VStack(spacing: 6) {
            Text(EqualizerCopy.compactDB(gain))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(gain == 0 ? Theme.muted : Theme.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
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
                        .frame(width: 16, height: 1.5)
                        .position(x: geo.size.width / 2, y: midY)
                    Capsule()
                        .fill(Theme.accent)
                        .frame(width: 4, height: max(abs(midY - y), 1))
                        .position(x: geo.size.width / 2, y: (midY + y) / 2)
                    Circle()
                        .fill(Theme.text)
                        .frame(width: 16, height: 16)
                        .overlay { Circle().strokeBorder(Theme.accent, lineWidth: 2.5) }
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
                .minimumScaleFactor(0.8)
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
        .accessibilityIdentifier("eq.band.\(bandIndex)")
    }
}
