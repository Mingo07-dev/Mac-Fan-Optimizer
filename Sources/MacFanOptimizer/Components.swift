import FanCore
import SwiftUI

func temperatureColor(_ t: Double) -> Color {
    switch t {
    case ..<60: return .green
    case ..<75: return .yellow
    case ..<88: return .orange
    default: return .red
    }
}

func fanName(_ index: Int, count: Int) -> String {
    count == 2 ? (index == 0 ? "Ventola sinistra" : "Ventola destra") : "Ventola \(index + 1)"
}

/// Picker of Default / Auto / Manual / presets.
struct ModePicker: View {
    @EnvironmentObject var model: AppModel
    let selection: ControlMode
    let onSelect: (ControlMode) -> Void

    var body: some View {
        HStack(spacing: 6) {
            Picker("", selection: Binding(get: { selection }, set: { onSelect($0) })) {
                Text("Default").tag(ControlMode.system)
                Text("Auto").tag(ControlMode.auto)
                Text("Manuale").tag(ControlMode.manual)
                if case .preset = selection { Text("Preset").tag(selection) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Menu {
                ForEach(model.presets) { p in
                    Button(p.name) { onSelect(.preset(p.id)) }
                }
            } label: {
                Text(presetLabel)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Preset con curva personalizzata")
        }
    }

    private var presetLabel: String {
        if case .preset(let id) = selection { return model.preset(id)?.name ?? "Preset" }
        return "Preset"
    }

}

struct HelperBanner: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        if model.helperStatus == .missing || model.helperStatus == .outdated {
            HStack {
                Image(systemName: "lock.shield")
                Text(model.helperStatus == .missing ? "Serve l'helper per controllare le ventole." : "Helper da aggiornare.")
                    .font(.callout)
                Spacer()
                Button("Installa") { model.installHelper() }
            }
            .padding(8)
            .background(.orange.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
        }
        if let e = model.lastError {
            Label(e, systemImage: "exclamationmark.triangle")
                .font(.caption)
                .foregroundStyle(.red)
        }
    }
}
