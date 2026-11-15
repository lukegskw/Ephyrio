import SwiftUI
import UIKit

/// The A to Z strip at the edge of a long list: touch or drag along it to jump to a letter.
struct LetterIndex: View {
    let letters: [Character]
    let select: (Character) -> Void

    @State private var active: Character?
    @State private var accessibleIndex = 0
    private let feedback = UISelectionFeedbackGenerator()

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height / CGFloat(max(letters.count, 1))
            VStack(spacing: 0) {
                ForEach(letters, id: \.self) { letter in
                    Text(String(letter))
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(active == letter ? Theme.onAccent : Theme.accent)
                        .frame(maxWidth: .infinity)
                        .frame(height: height)
                        .background { if active == letter { Circle().fill(Theme.accent) } }
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { value in
                    let index = min(max(Int(value.location.y / height), 0), letters.count - 1)
                    choose(index)
                }
                .onEnded { _ in active = nil })
        }
        .frame(width: 22)
        // Dragging on 27 tiny targets is not an option for VoiceOver: one adjustable control steps letter by letter.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.text("Jump to letter"))
        .accessibilityValue(String(letters[min(accessibleIndex, letters.count - 1)]))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: accessibleIndex = min(accessibleIndex + 1, letters.count - 1)
            case .decrement: accessibleIndex = max(accessibleIndex - 1, 0)
            @unknown default: break
            }
            select(letters[accessibleIndex])
        }
        .accessibilityIdentifier("library.letterIndex")
    }

    private func choose(_ index: Int) {
        let letter = letters[index]
        guard letter != active else { return }
        active = letter
        accessibleIndex = index
        feedback.selectionChanged()
        select(letter)
    }
}
