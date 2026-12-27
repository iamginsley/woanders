import SwiftUI

/// Chip that shows and changes when the location resets on its own.
struct AutoResetControl: View {
    let model: MapViewModel
    @State private var isPresented = false
    @State private var time = Date.now.addingTimeInterval(3_600)

    var body: some View {
        if model.canScheduleReset {
            Button { isPresented.toggle() } label: {
                Label(title, systemImage: "timer").imageScale(.small)
            }
            .buttonStyle(ChipButtonStyle(isSelected: model.resetDate != nil))
            .fixedSize()
            .help("Automatisch auf den echten Standort zurücksetzen")
            .accessibilityLabel(model.resetDate.map { "Automatisches Zurücksetzen: \($0.timeLabel)" }
                ?? "Automatisch zurücksetzen")
            .popover(isPresented: $isPresented, arrowEdge: .top) { options }
        }
    }

    private var title: String { model.resetDate.map { "Zurück um \($0.timeLabel)" } ?? "Timer" }

    private var options: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Automatisch zurücksetzen").font(.headline)
            HStack(spacing: 6) {
                ForEach(MapViewModel.resetDelays, id: \.self) { delay in
                    Button(delay.durationLabel) { choose(.now.addingTimeInterval(delay)) }
                        .buttonStyle(ChipButtonStyle())
                        .accessibilityLabel("In \(delay.durationLabel)")
                }
            }
            HStack {
                DatePicker("Um", selection: $time, displayedComponents: .hourAndMinute).fixedSize()
                Spacer()
                Button("Übernehmen") { choose(MapViewModel.nextDate(matching: time)) }
                    .buttonStyle(ChipButtonStyle(isProminent: true))
            }
            Text("Woanders muss geöffnet und das iPhone erreichbar sein. Der Mac bleibt bis dahin wach, der Deckel darf nicht zu sein.")
                .font(.callout)
                .foregroundStyle(.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if model.resetDate != nil {
                Button("Timer ausschalten") { choose(nil) }.buttonStyle(ChipButtonStyle())
            }
        }
        .padding(16)
        .frame(width: 340, alignment: .leading)
        .foregroundStyle(.ink)
    }

    private func choose(_ date: Date?) {
        model.scheduleReset(at: date)
        isPresented = false
    }
}
