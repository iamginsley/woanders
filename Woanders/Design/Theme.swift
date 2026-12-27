import SwiftUI

/// Woanders has its own look around the map: opaque graphite and white panels instead of glass.
/// Orange always and only means "simulated".
enum Theme {
    static let panelRadius: CGFloat = 28
    static let fieldRadius: CGFloat = 14
    static let controlRadius: CGFloat = 10
    static let fieldHeight: CGFloat = 40
}

private struct PanelBackground: ViewModifier {
    let radius: CGFloat
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background(.surface, in: shape)
            .overlay(shape.strokeBorder(.ink.opacity(contrast == .increased ? 0.6 : 0.1)))
            .compositingGroup()
            .shadow(color: .black.opacity(0.18), radius: 16, y: 8)
    }
}

extension View {
    func panel(radius: CGFloat) -> some View { modifier(PanelBackground(radius: radius)) }
}

/// Flat button for places and secondary actions.
struct ChipButtonStyle: ButtonStyle {
    var isSelected = false
    var isProminent = false
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(isSelected || isProminent ? .semibold : .medium)
            .foregroundStyle(isProminent ? .surface : .ink)
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(minHeight: 32)
            .background(fill, in: .rect(cornerRadius: Theme.controlRadius))
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.45)
            .contentShape(.rect(cornerRadius: Theme.controlRadius))
            .onHover { isHovered = $0 }
    }

    private var fill: Color {
        if isProminent { return .ink.opacity(isHovered ? 0.85 : 1) }
        return isSelected || isHovered ? .controlSelected : .control
    }
}

/// Icon without a background until the pointer is over it.
struct IconButtonStyle: ButtonStyle {
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .foregroundStyle(.ink)
            .frame(width: 32, height: 32)
            .background(isHovered ? Color.control : .clear, in: .rect(cornerRadius: Theme.controlRadius))
            .opacity(configuration.isPressed ? 0.6 : 1)
            .contentShape(.rect)
            .onHover { isHovered = $0 }
    }
}

/// The two main commands of the control panel.
struct LargeButtonStyle: ButtonStyle {
    let fill: Color
    let text: Color
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.title3.weight(.bold))
            .foregroundStyle(text)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 20)
            .frame(minHeight: 52)
            .background(fill.opacity(isHovered && isEnabled ? 0.88 : 1), in: .rect(cornerRadius: 16))
            .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
            .contentShape(.rect(cornerRadius: 16))
            .onHover { isHovered = $0 }
    }
}
