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

/// Pure SwiftUI focusable field backed by a hidden non-focusable `UITextField` that opens the native tvOS keyboard
/// on click, preventing UIKit's private `_UIFloatingContentView` focus platter from ever appearing.
struct TVInputField: View {
    let placeholder: String
    @Binding var text: String
    var isSecure: Bool = false
    var keyboardType: UIKeyboardType = .default
    var textContentType: UITextContentType? = nil
    var returnKeyType: UIReturnKeyType = .done
    var accessibilityIdentifier: String? = nil
    var onSubmit: (() -> Void)? = nil

    @State private var editTrigger = 0

    var body: some View {
        Button {
            editTrigger &+= 1
        } label: {
            Text(displayText)
                .font(.body)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(TVInputFieldButtonStyle(isEmpty: text.isEmpty))
        .background {
            TVHiddenTextFieldBridge(
                placeholder: placeholder,
                text: $text,
                isSecure: isSecure,
                keyboardType: keyboardType,
                textContentType: textContentType,
                returnKeyType: returnKeyType,
                editTrigger: editTrigger,
                onSubmit: onSubmit
            )
            .frame(width: 1, height: 1)
            .opacity(0.01)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .accessibilityLabel(placeholder)
        .accessibilityValue(isSecure ? (text.isEmpty ? "" : String(repeating: "•", count: text.count)) : text)
        .accessibilityIdentifier(accessibilityIdentifier ?? "")
    }

    private var displayText: String {
        if text.isEmpty { return placeholder }
        return isSecure ? String(repeating: "•", count: text.count) : text
    }
}

private struct TVInputFieldButtonStyle: ButtonStyle {
    let isEmpty: Bool

    func makeBody(configuration: Configuration) -> some View {
        BodyView(configuration: configuration, isEmpty: isEmpty)
    }

    private struct BodyView: View {
        let configuration: Configuration
        let isEmpty: Bool
        @Environment(\.isFocused) private var isFocused

        var body: some View {
            configuration.label
                .foregroundStyle(isEmpty ? (isFocused ? Theme.text.opacity(0.72) : Theme.muted) : Theme.text)
                .padding(.horizontal, 24)
                .padding(.vertical, 16)
                .frame(minHeight: 76, alignment: .leading)
                .background(isFocused ? Theme.ink2 : Theme.ink3, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(isFocused ? Theme.accent : Theme.line, lineWidth: isFocused ? 3 : 1.5)
                }
                .shadow(color: isFocused ? Theme.accent.opacity(0.35) : .clear, radius: 12, y: 4)
                .scaleEffect(configuration.isPressed ? 0.99 : 1.0)
                .animation(.easeOut(duration: 0.14), value: isFocused)
        }
    }
}

private struct TVHiddenTextFieldBridge: UIViewRepresentable {
    let placeholder: String
    @Binding var text: String
    let isSecure: Bool
    let keyboardType: UIKeyboardType
    let textContentType: UITextContentType?
    let returnKeyType: UIReturnKeyType
    let editTrigger: Int
    let onSubmit: (() -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text, onSubmit: onSubmit)
    }

    func makeUIView(context: Context) -> NonFocusableTextField {
        let field = NonFocusableTextField()
        field.borderStyle = .none
        field.backgroundColor = .clear
        field.textColor = .clear
        field.tintColor = .clear
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.textChanged(_:)), for: .editingChanged)
        return field
    }

    func updateUIView(_ field: NonFocusableTextField, context: Context) {
        context.coordinator.text = $text
        context.coordinator.onSubmit = onSubmit
        if field.text != text { field.text = text }
        field.placeholder = placeholder
        field.isSecureTextEntry = isSecure
        field.keyboardType = keyboardType
        field.textContentType = textContentType
        field.returnKeyType = returnKeyType
        if context.coordinator.lastEditTrigger != editTrigger {
            context.coordinator.lastEditTrigger = editTrigger
            DispatchQueue.main.async {
                field.allowFocusBriefly = true
                field.becomeFirstResponder()
            }
        }
    }

    final class NonFocusableTextField: UITextField {
        var allowFocusBriefly = false
        override var canBecomeFocused: Bool { allowFocusBriefly }
    }

    @MainActor final class Coordinator: NSObject, UITextFieldDelegate {
        var text: Binding<String>
        var onSubmit: (() -> Void)?
        var lastEditTrigger = 0

        init(text: Binding<String>, onSubmit: (() -> Void)?) {
            self.text = text
            self.onSubmit = onSubmit
        }

        @objc func textChanged(_ sender: UITextField) {
            text.wrappedValue = sender.text ?? ""
        }

        func textFieldDidEndEditing(_ textField: UITextField) {
            (textField as? NonFocusableTextField)?.allowFocusBriefly = false
            text.wrappedValue = textField.text ?? ""
        }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            text.wrappedValue = textField.text ?? ""
            (textField as? NonFocusableTextField)?.allowFocusBriefly = false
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
