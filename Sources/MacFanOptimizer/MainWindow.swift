import Charts
import FanCore
import SwiftUI

enum Section: String, CaseIterable, Identifiable {
    case fans = "Ventole"
    case sensors = "Sensori"
    case curves = "Curve e preset"
    case auto = "Modalità Auto"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .fans: return "fan"
        case .sensors: return "thermometer.medium"
        case .curves: return "chart.xyaxis.line"
        case .auto: return "wand.and.stars"
        }
    }
}

struct MainWindow: View {
    @EnvironmentObject var model: AppModel
    @State private var section: Section? = .fans

    var body: some View {
        NavigationSplitView {
            List(Section.allCases, selection: $section) { s in
                Label(s.rawValue, systemImage: s.icon).tag(s)
            }
            .navigationSplitViewColumnWidth(190)
        } detail: {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HelperBanner()
                    switch section ?? .fans {
                    case .fans: FansView()
                    case .sensors: SensorsView()
                    case .curves: CurvesView()
                    case .auto: AutoView()
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationTitle(section?.rawValue ?? "")
        }
        .onAppear { NSApp.setActivationPolicy(.regular) }
        .onDisappear { NSApp.setActivationPolicy(.accessory) }
    }
}

// MARK: Fans

struct FansView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Toggle("Gestisci tutte le ventole allo stesso modo", isOn: Binding(get: { model.synced }, set: { model.synced = $0 }))
                .toggleStyle(.checkbox)

            if model.synced {
                GroupBox {
                    VStack(alignment: .leading, spacing: 10) {
                        ModePicker(selection: model.mode) { model.setModeForAll($0) }
                        PercentSlider(value: model.manual.all, rpmHint: rpmHint(nil)) { model.setManual(percent: $0, fan: nil) }
                        ForEach(model.fans) { FanStatusRow(fan: $0) }
                    }
                    .padding(6)
                } label: { Text("Tutte le ventole").font(.headline) }
            } else {
                ForEach(model.fans) { fan in
                    GroupBox {
                        VStack(alignment: .leading, spacing: 10) {
                            ModePicker(selection: model.effectiveMode(for: fan.index)) { model.setMode($0, fan: fan.index) }
                            PercentSlider(value: model.manual.percent(for: fan.index), rpmHint: rpmHint(fan.index)) {
                                model.setManual(percent: $0, fan: fan.index)
                            }
                            FanStatusRow(fan: fan)
                        }
                        .padding(6)
                    } label: { Text(fanName(fan.index, count: model.fans.count)).font(.headline) }
                }
            }

            Text("Default lascia il controllo a macOS. Auto mantiene il chip intorno a \(Int(model.auto.target)) °C privilegiando le temperature al silenzio. Spostare lo slider passa in Manuale.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Toggle("Avvia al login", isOn: Binding(get: { model.launchAtLogin }, set: { model.launchAtLogin = $0 }))
                .toggleStyle(.checkbox)
        }
    }

    private func rpmHint(_ fan: Int?) -> (Double) -> String {
        { percent in
            let fans = fan.map { i in model.fans.filter { $0.index == i } } ?? model.fans
            return fans.map { "\(Int($0.rpm(forPercent: percent)))" }.joined(separator: " / ") + " rpm"
        }
    }
}

struct PercentSlider: View {
    let value: Double
    let rpmHint: (Double) -> String
    let onChange: (Double) -> Void

    var body: some View {
        HStack {
            Text("Manuale").font(.callout)
            Slider(value: Binding(get: { value }, set: { onChange($0.rounded()) }), in: 0...100)
            Text("\(Int(value))% · \(rpmHint(value))").monospacedDigit().font(.callout).frame(width: 170, alignment: .trailing)
        }
    }
}

struct FanStatusRow: View {
    @EnvironmentObject var model: AppModel
    let fan: FanInfo

    var body: some View {
        HStack {
            Image(systemName: "fan")
            Text(fanName(fan.index, count: model.fans.count))
            ProgressView(value: fan.percent, total: 100).frame(maxWidth: 220)
            Text("\(Int(fan.actual)) rpm").monospacedDigit().frame(width: 80, alignment: .trailing)
            Text("(\(Int(fan.minimum))–\(Int(fan.maximum)))").font(.caption).foregroundStyle(.secondary)
            Spacer()
            Text(model.modeName(model.effectiveMode(for: fan.index))).font(.caption)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(.quaternary, in: Capsule())
        }
        .font(.callout)
    }
}

// MARK: Sensors

struct SensorsView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(model.groups) { g in
                GroupBox {
                    let list = model.sensors.filter { $0.group == g.group }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 12)], alignment: .leading, spacing: 6) {
                        ForEach(list) { s in
                            HStack {
                                Text(s.name).lineLimit(1)
                                Text(s.key).font(.caption2).foregroundStyle(.tertiary)
                                Spacer()
                                Text(String(format: "%.1f °C", s.value)).monospacedDigit().foregroundStyle(temperatureColor(s.value))
                            }
                            .font(.callout)
                        }
                    }
                    .padding(4)
                } label: {
                    HStack {
                        Text(g.group.rawValue).font(.headline)
                        Text("media \(Int(g.average.rounded()))° · max \(Int(g.maximum.rounded()))° · \(g.count) sensori")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}

// MARK: Curves & presets

struct CurvesView: View {
    @EnvironmentObject var model: AppModel
    @State private var selected: UUID?

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading) {
                List(selection: $selected) {
                    ForEach(model.presets) { p in
                        HStack {
                            Text(p.name)
                            if isActive(p.id) { Spacer(); Image(systemName: "checkmark").foregroundStyle(.tint) }
                        }
                        .tag(p.id)
                    }
                }
                .frame(width: 200, height: 260)
                HStack {
                    Menu {
                        Button("Vuoto") { selected = model.addPreset(from: FanPreset(name: "Nuovo preset", curve: FanCurve(points: [CurvePoint(45, 0), CurvePoint(70, 50), CurvePoint(85, 100)]))).id }
                        Divider()
                        ForEach(FanPreset.templates) { t in
                            Button("Da \(t.name)") { selected = model.addPreset(from: t).id }
                        }
                    } label: { Image(systemName: "plus") }
                    .fixedSize()
                    Button {
                        if let id = selected, let p = model.preset(id) { selected = model.addPreset(from: p).id }
                    } label: { Image(systemName: "plus.square.on.square") }
                    .help("Duplica")
                    .disabled(selected == nil)
                    Button {
                        if let id = selected { model.deletePreset(id); selected = model.presets.first?.id }
                    } label: { Image(systemName: "minus") }
                    .disabled(selected == nil)
                }
            }

            if let id = selected, let index = model.presets.firstIndex(where: { $0.id == id }) {
                PresetEditor(preset: $model.presets[index])
            } else {
                Text("Seleziona o crea un preset").foregroundStyle(.secondary).frame(maxWidth: .infinity)
            }
        }
        .onAppear { if selected == nil { selected = model.presets.first?.id } }
    }

    private func isActive(_ id: UUID) -> Bool {
        model.mode == .preset(id) || model.fanModes.values.contains(.preset(id))
    }
}

struct PresetEditor: View {
    @EnvironmentObject var model: AppModel
    @Binding var preset: FanPreset
    @State private var dragging: UUID?

    private let tempRange = 30.0...105.0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                TextField("Nome", text: $preset.name).textFieldStyle(.roundedBorder).frame(maxWidth: 240)
                Picker("Sensore", selection: $preset.source) {
                    ForEach(TemperatureSource.allCases) { Text($0.rawValue).tag($0) }
                }
                .frame(maxWidth: 320)
                Spacer()
                Button("Usa questo preset") { model.setModeForAll(.preset(preset.id)) }
                    .buttonStyle(.borderedProminent)
            }

            chart.frame(height: 280)

            Text("Trascina i punti sul grafico. La linea rossa è la temperatura attuale del sensore scelto.")
                .font(.caption).foregroundStyle(.secondary)

            ForEach($preset.curve.points) { $point in
                HStack {
                    Stepper("\(Int(point.temperature)) °C", value: $point.temperature, in: tempRange, step: 1).frame(width: 130)
                    Slider(value: $point.percent, in: 0...100, step: 1)
                    Text("\(Int(point.percent))%").monospacedDigit().frame(width: 44, alignment: .trailing)
                    Button(role: .destructive) {
                        preset.curve.points.removeAll { $0.id == point.id }
                    } label: { Image(systemName: "trash") }
                    .buttonStyle(.borderless)
                    .disabled(preset.curve.points.count <= 2)
                }
            }
            Button("Aggiungi punto") {
                let last = preset.curve.points.map(\.temperature).max() ?? 60
                let t = min(last + 5, tempRange.upperBound)
                preset.curve.points.append(CurvePoint(t, preset.curve.percent(at: t)))
                preset.curve.points.sort { $0.temperature < $1.temperature }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private var current: Double? { preset.source.value(from: model.groups) }

    private var chart: some View {
        let sorted = preset.curve.points.sorted { $0.temperature < $1.temperature }
        return Chart {
            ForEach(sorted) { p in
                LineMark(x: .value("Temperatura", p.temperature), y: .value("Ventole", p.percent))
                    .interpolationMethod(.linear)
                AreaMark(x: .value("Temperatura", p.temperature), y: .value("Ventole", p.percent))
                    .foregroundStyle(.tint.opacity(0.12))
                PointMark(x: .value("Temperatura", p.temperature), y: .value("Ventole", p.percent))
                    .symbolSize(dragging == p.id ? 160 : 90)
            }
            if let t = current {
                RuleMark(x: .value("Attuale", t))
                    .foregroundStyle(.red)
                    .annotation(position: .top, alignment: .leading) {
                        Text("\(Int(t))° → \(Int(preset.curve.percent(at: t)))%").font(.caption2).foregroundStyle(.red)
                    }
            }
        }
        .chartXScale(domain: tempRange)
        .chartYScale(domain: 0...100)
        .chartXAxisLabel("°C")
        .chartYAxisLabel("% ventole")
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { drag in
                            guard let plot = proxy.plotFrame else { return }
                            let origin = geo[plot].origin
                            let loc = CGPoint(x: drag.location.x - origin.x, y: drag.location.y - origin.y)
                            if dragging == nil {
                                dragging = preset.curve.points.min { distance($0, loc, proxy) < distance($1, loc, proxy) }
                                    .flatMap { distance($0, loc, proxy) < 24 ? $0.id : nil }
                            }
                            guard let id = dragging, let i = preset.curve.points.firstIndex(where: { $0.id == id }),
                                  let t: Double = proxy.value(atX: loc.x), let p: Double = proxy.value(atY: loc.y) else { return }
                            preset.curve.points[i].temperature = min(max(t.rounded(), tempRange.lowerBound), tempRange.upperBound)
                            preset.curve.points[i].percent = min(max(p.rounded(), 0), 100)
                        }
                        .onEnded { _ in
                            dragging = nil
                            preset.curve.points.sort { $0.temperature < $1.temperature }
                        })
            }
        }
    }

    private func distance(_ p: CurvePoint, _ loc: CGPoint, _ proxy: ChartProxy) -> CGFloat {
        guard let pos = proxy.position(for: (p.temperature, p.percent)) else { return .infinity }
        return hypot(pos.x - loc.x, pos.y - loc.y)
    }
}

// MARK: Auto

struct AutoView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    labeledSlider("Temperatura obiettivo", value: $model.auto.target, range: 50...85, unit: "°C")
                    labeledSlider("Velocità minima", value: $model.auto.floor, range: 0...60, unit: "%")
                    labeledSlider("Soglia emergenza (100%)", value: $model.auto.emergency, range: 80...105, unit: "°C")
                    Picker("Sensore di controllo", selection: $model.auto.source) {
                        ForEach(TemperatureSource.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .frame(maxWidth: 440)
                    HStack {
                        Text("Uscita attuale del controllo: \(Int(model.autoOutput))%").monospacedDigit()
                        Spacer()
                        Button("Attiva Auto") { model.setModeForAll(.auto) }.buttonStyle(.borderedProminent)
                            .disabled(model.mode == .auto && model.synced)
                    }
                }
                .padding(6)
            } label: { Text("Impostazioni").font(.headline) }

            Text("Auto è un regolatore PI: sale rapidamente appena la temperatura supera l'obiettivo e scende lentamente, così le ventole non oscillano durante i carichi a raffica (es. modelli IA). Il rumore non è considerato.")
                .font(.caption).foregroundStyle(.secondary)

            GroupBox {
                Chart {
                    ForEach(model.history) { s in
                        LineMark(x: .value("Ora", s.date), y: .value("°C", s.control), series: .value("Serie", "Controllo"))
                            .foregroundStyle(by: .value("Serie", "Temperatura controllo (°C)"))
                        LineMark(x: .value("Ora", s.date), y: .value("°C", s.hottest), series: .value("Serie", "Max"))
                            .foregroundStyle(by: .value("Serie", "Sensore più caldo (°C)"))
                        LineMark(x: .value("Ora", s.date), y: .value("%", s.fanPercent), series: .value("Serie", "Ventole"))
                            .foregroundStyle(by: .value("Serie", "Ventole (%)"))
                    }
                    RuleMark(y: .value("Obiettivo", model.auto.target)).lineStyle(StrokeStyle(dash: [4, 4])).foregroundStyle(.secondary)
                }
                .chartYScale(domain: 0...105)
                .frame(height: 240)
                .padding(6)
            } label: { Text("Ultimi 15 minuti").font(.headline) }
        }
    }

    private func labeledSlider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, unit: String) -> some View {
        HStack {
            Text(title).frame(width: 190, alignment: .leading)
            Slider(value: value, in: range, step: 1)
            Text("\(Int(value.wrappedValue)) \(unit)").monospacedDigit().frame(width: 60, alignment: .trailing)
        }
    }
}
