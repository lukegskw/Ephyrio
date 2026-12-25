import SwiftUI
#if os(tvOS)
import UIKit
#endif

/// ADR-001: one palette for iOS, tvOS and macOS. Green is an accent; surfaces stay graphite.
enum Theme {
    static let ink = color(0x0d100e)
    static let onAccent = ink
    static let ink2 = color(0x141815)
    static let ink3 = color(0x1c211e)
    static let line = color(0x28302b)
    static let text = color(0xf3f5f3)
    static let muted = color(0x8f9a93)
    static let accent = color(0x2bb673)
    /// Only for a faint wash behind album headers and Now Playing, never a solid surface.
    static let brandTint = color(0x006437).opacity(0.3)
    static let gold = color(0xe9c46a)

    private static func color(_ hex: UInt32) -> Color {
        Color(.sRGB, red: Double((hex >> 16) & 0xff) / 255,
              green: Double((hex >> 8) & 0xff) / 255, blue: Double(hex & 0xff) / 255, opacity: 1)
    }
}

#if os(tvOS)
/// Unified tvOS focus appearance: neutral graphite at rest, Theme.accent green with dark ink when focused.
struct EphyrioFocusButtonStyle: ButtonStyle {
    enum Emphasis { case standard, compact, prominent, row, iconCircle }
    var emphasis: Emphasis = .standard
    var isActive: Bool = false
    var activeForeground: Color = Theme.accent

    func makeBody(configuration: Configuration) -> some View {
        BodyView(configuration: configuration, emphasis: emphasis, isActive: isActive, activeForeground: activeForeground)
    }

    private struct BodyView: View {
        let configuration: Configuration
        let emphasis: Emphasis
        let isActive: Bool
        let activeForeground: Color
        @Environment(\.isFocused) private var isFocused
        @Environment(\.isEnabled) private var isEnabled

        private var isDestructive: Bool { configuration.role == .destructive }

        private var backgroundColor: Color {
            if !isEnabled { return Theme.ink3.opacity(0.6) }
            if isFocused { return Theme.accent }
            switch emphasis {
            case .prominent: return Theme.accent.opacity(0.85)
            case .row: return Theme.ink2
            case .standard, .compact, .iconCircle: return Theme.ink3
            }
        }

        private var foregroundColor: Color {
            if !isEnabled { return Theme.muted }
            if isFocused { return Theme.onAccent }
            if emphasis == .prominent { return Theme.onAccent }
            if isDestructive { return .red }
            return isActive ? activeForeground : Theme.text
        }

        private var borderColor: Color {
            if isFocused { return Theme.text.opacity(0.28) }
            if isActive { return activeForeground.opacity(0.75) }
            if emphasis == .prominent { return Theme.accent }
            return Theme.line
        }

        var body: some View {
            let cornerRadius: CGFloat = emphasis == .row ? 16 : 999
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            configuration.label
                .font(emphasis == .compact ? .callout : .body)
                .fontWeight(isFocused || emphasis == .prominent ? .semibold : .medium)
                .frame(width: emphasis == .iconCircle ? 88 : nil, height: emphasis == .iconCircle ? 88 : nil)
                .frame(maxWidth: emphasis == .row ? .infinity : nil, alignment: emphasis == .row ? .leading : .center)
                .foregroundStyle(foregroundColor)
                .padding(.horizontal, paddingX)
                .padding(.vertical, paddingY)
                .background(backgroundColor, in: shape)
                .overlay { shape.strokeBorder(borderColor, lineWidth: isFocused ? 2 : 1.5) }
                .scaleEffect(configuration.isPressed ? 0.98 : (isFocused ? 1.03 : 1.0))
                .shadow(color: isFocused ? Theme.accent.opacity(0.4) : .clear, radius: 14, y: 6)
                .animation(.easeOut(duration: 0.14), value: isFocused)
                .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
        }

        private var paddingX: CGFloat {
            switch emphasis {
            case .iconCircle: 0
            case .compact: 20
            case .row: 28
            case .standard, .prominent: 28
            }
        }
        private var paddingY: CGFloat {
            switch emphasis {
            case .iconCircle: 0
            case .compact: 8
            case .row: 18
            case .standard, .prominent: 14
            }
        }
    }
}

/// Plain UITextField without tvOS's white focus capsule, framed with the shared dark surface and accent ring.
struct TVInputField: View {
    let placeholder: String
    @Binding var text: String
    var isSecure: Bool = false
    var keyboardType: UIKeyboardType = .default
    var textContentType: UITextContentType? = nil
    var returnKeyType: UIReturnKeyType = .done
    var accessibilityIdentifier: String? = nil
    var onSubmit: (() -> Void)? = nil

    @State private var isFocused = false

    var body: some View {
        ZStack(alignment: .leading) {
            if text.isEmpty {
                Text(placeholder)
                    .font(.body)
                    .foregroundStyle(isFocused ? Theme.text.opacity(0.68) : Theme.muted)
                    .lineLimit(1)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            TVTextFieldRepresentable(
                placeholder: placeholder,
                text: $text,
                isSecure: isSecure,
                keyboardType: keyboardType,
                textContentType: textContentType,
                returnKeyType: returnKeyType,
                accessibilityID: accessibilityIdentifier,
                onFocusChange: { isFocused = $0 },
                onSubmit: onSubmit
            )
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .background(isFocused ? Theme.ink2 : Theme.ink3, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(isFocused ? Theme.accent : Theme.line, lineWidth: isFocused ? 3 : 1.5)
        }
        .shadow(color: isFocused ? Theme.accent.opacity(0.35) : .clear, radius: 12, y: 4)
        .animation(.easeOut(duration: 0.14), value: isFocused)
    }
}

private struct TVTextFieldRepresentable: UIViewRepresentable {
    let placeholder: String
    @Binding var text: String
    let isSecure: Bool
    let keyboardType: UIKeyboardType
    let textContentType: UITextContentType?
    let returnKeyType: UIReturnKeyType
    let accessibilityID: String?
    let onFocusChange: (Bool) -> Void
    let onSubmit: (() -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, onSubmit: onSubmit)
    }

    func makeUIView(context: Context) -> NoWhiteFocusTextField {
        let field = NoWhiteFocusTextField()
        field.borderStyle = .none
        field.background = nil
        field.disabledBackground = nil
        field.backgroundColor = .clear
        field.isOpaque = false
        field.placeholder = nil
        field.textColor = UIColor(Theme.text)
        field.tintColor = UIColor(Theme.accent)
        field.font = UIFont.preferredFont(forTextStyle: .body)
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.textChanged(_:)), for: .editingChanged)
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentHuggingPriority(.required, for: .vertical)
        field.setContentCompressionResistancePriority(.required, for: .vertical)
        return field
    }

    func updateUIView(_ field: NoWhiteFocusTextField, context: Context) {
        context.coordinator.text = $text
        context.coordinator.onSubmit = onSubmit
        field.onFocusChange = onFocusChange
        if field.text != text { field.text = text }
        field.attributedPlaceholder = nil
        field.placeholder = nil
        field.isSecureTextEntry = isSecure
        field.keyboardType = keyboardType
        field.textContentType = textContentType
        field.returnKeyType = returnKeyType
        field.accessibilityIdentifier = accessibilityID
        field.accessibilityLabel = placeholder
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: NoWhiteFocusTextField, context: Context) -> CGSize? {
        let height = uiView.intrinsicContentSize.height
        return CGSize(width: proposal.width ?? uiView.intrinsicContentSize.width, height: max(height, 44))
    }

    final class NoWhiteFocusTextField: UITextField {
        var onFocusChange: ((Bool) -> Void)?

        override func layoutSubviews() {
            super.layoutSubviews()
            clearFocusBackdrop(in: self)
        }

        override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
            super.didUpdateFocus(in: context, with: coordinator)
            clearFocusBackdrop(in: self)
            textColor = UIColor(Theme.text)
            coordinator.addCoordinatedAnimations({
                self.clearFocusBackdrop(in: self)
                self.textColor = UIColor(Theme.text)
            }, completion: {
                self.clearFocusBackdrop(in: self)
                self.textColor = UIColor(Theme.text)
            })
            onFocusChange?(isFocused)
        }

        private func clearFocusBackdrop(in root: UIView) {
            root.backgroundColor = .clear
            root.layer.backgroundColor = nil
            root.layer.borderWidth = 0
            for subview in root.subviews {
                let typeName = String(describing: type(of: subview))
                let preservesContent = subview is UILabel
                    || typeName.contains("Canvas")
                    || typeName.contains("FieldEditor")
                    || (typeName.contains("Text") && !typeName.contains("Background"))
                    || typeName.contains("Cursor")
                    || typeName.contains("Selection")
                if !preservesContent {
                    if let effectView = subview as? UIVisualEffectView {
                        effectView.effect = nil
                        effectView.backgroundColor = .clear
                        effectView.layer.backgroundColor = nil
                        if effectView.contentView.subviews.isEmpty {
                            effectView.alpha = 0
                            continue
                        }
                    }
                    if typeName.contains("FloatingContent") {
                        // The floating content view wraps the editable text; clear its plate, keep its content.
                        subview.backgroundColor = .clear
                        subview.layer.backgroundColor = nil
                        subview.layer.borderWidth = 0
                        subview.layer.shadowOpacity = 0
                        subview.alpha = 1
                    } else if subview is UIImageView
                                || typeName.contains("Background")
                                || typeName.contains("Platter")
                                || typeName.contains("Floating")
                                || typeName.contains("Backdrop")
                                || typeName.contains("Effect") {
                        subview.alpha = 0
                        subview.backgroundColor = .clear
                        subview.layer.backgroundColor = nil
                    }
                }
                clearFocusBackdrop(in: subview)
            }
        }
    }

    @MainActor final class Coordinator: NSObject, UITextFieldDelegate {
        var text: Binding<String>
        var onSubmit: (() -> Void)?

        init(text: Binding<String>, onSubmit: (() -> Void)?) {
            self.text = text
            self.onSubmit = onSubmit
        }

        @objc func textChanged(_ sender: UITextField) {
            text.wrappedValue = sender.text ?? ""
        }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            textField.resignFirstResponder()
            onSubmit?()
            return true
        }
    }
}
#endif

extension View {
    func jellyProminentButton() -> some View {
        #if os(tvOS)
        buttonStyle(EphyrioFocusButtonStyle(emphasis: .prominent))
        #else
        buttonStyle(.borderedProminent).foregroundStyle(Theme.onAccent)
        #endif
    }

    func jellySecondaryButton() -> some View {
        #if os(tvOS)
        buttonStyle(EphyrioFocusButtonStyle(emphasis: .standard))
        #else
        buttonStyle(.borderless)
        #endif
    }

    #if os(tvOS)
    func jellyCompactButton() -> some View {
        buttonStyle(EphyrioFocusButtonStyle(emphasis: .compact))
    }

    func jellyRowButton(isActive: Bool = false, activeForeground: Color = Theme.accent) -> some View {
        buttonStyle(EphyrioFocusButtonStyle(emphasis: .row, isActive: isActive, activeForeground: activeForeground))
    }

    func jellyIconButton(isActive: Bool = false, activeForeground: Color = Theme.accent) -> some View {
        buttonStyle(EphyrioFocusButtonStyle(emphasis: .iconCircle, isActive: isActive, activeForeground: activeForeground))
    }
    #endif

    func ephyrioTheme() -> some View {
        appLocale()
            .foregroundStyle(Theme.text)
            .tint(Theme.accent)
            .background(Theme.ink)
            .preferredColorScheme(.dark)
    }
}
