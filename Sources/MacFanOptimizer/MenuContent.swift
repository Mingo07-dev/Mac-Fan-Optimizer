import FanCore
import SwiftUI

/// Popover shown from the menu bar: mode, slider(s), fan speeds and grouped temperatures.
struct MenuContent: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Mac Fan Optimizer").font(.headline)
                Spacer()
                if !model.synced { Text("ventole separate").font(.caption).foregroundStyle(.secondary) }
            }

            HelperBanner()

            ModePicker(selection: model.mode) { model.setModeForAll($0) }

            if model.synced {
                slider(fan: nil, label: "Tutte le ventole")
            } else {
                ForEach(model.fans) { fan in slider(fan: fan.index, label: fanName(fan.index, count: model.fans.count)) }
            }

            Divider()

            ForEach(model.fans) { fan in
                HStack {
                    Image(systemName: "fan")
                    Text(fanName(fan.index, count: model.fans.count))
                    Spacer()
                    Text("\(Int(fan.actual)) rpm").monospacedDigit()
                    Text("\(Int(fan.percent))%").monospacedDigit().foregroundStyle(.secondary).frame(width: 40, alignment: .trailing)
                }
                .font(.callout)
            }

            Divider()

            ForEach(model.groups) { g in
                HStack {
                    Text(g.group.rawValue)
                    Spacer()
                    Text("\(Int(g.average.rounded()))°").monospacedDigit().foregroundStyle(temperatureColor(g.average))
                    Text("max \(Int(g.maximum.rounded()))°").monospacedDigit().font(.caption).foregroundStyle(.secondary)
                        .frame(width: 52, alignment: .trailing)
                }
                .font(.callout)
            }

            Divider()

            HStack {
                Button("Apri finestra…") { showMainWindow(openWindow) }
                Spacer()
                Button("Esci") {
                    model.releaseAll()
                    NSApp.terminate(nil)
                }
            }
        }
        .padding(14)
        .frame(width: 320)
    }

    @ViewBuilder
    private func slider(fan: Int?, label: String) -> some View {
        let value = fan.map { model.manual.percent(for: $0) } ?? model.manual.all
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(label).font(.caption)
                Spacer()
                Text("\(Int(value))%").font(.caption).monospacedDigit()
            }
            Slider(value: Binding(get: { value }, set: { model.setManual(percent: $0.rounded(), fan: fan) }), in: 0...100)
                .controlSize(.small)
        }
    }
}
