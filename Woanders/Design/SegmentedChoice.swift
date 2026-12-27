import SwiftUI

/// Small switch between a few options, in the look of the big one.
struct SegmentedChoice<Option: Hashable>: View {
    let label: String
    let options: [Option]
    let selection: Option
    let title: (Option) -> String
    let choose: (Option) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.self) { option in
                let isOn = option == selection
                Button { choose(option) } label: {
                    Text(title(option))
                        .fontWeight(isOn ? .semibold : .medium)
                        .foregroundStyle(isOn ? .ink : .inkSecondary)
                        .lineLimit(1)
                        .padding(.horizontal, 12)
                        .frame(maxWidth: .infinity, minHeight: 28)
                        .background(isOn ? Color.controlSelected : .clear, in: .rect(cornerRadius: 8))
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .padding(2)
        .background(.control, in: .rect(cornerRadius: Theme.controlRadius))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}
