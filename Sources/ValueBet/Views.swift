import SwiftUI
import ValueCore

private func percent(_ value: Double) -> String { String(format: "%.0f %%", value * 100) }
private func decimal(_ value: Double) -> String { String(format: "%.2f", value) }
private func when(_ date: Date) -> String { date.formatted(.dateTime.weekday(.abbreviated).day().month().hour().minute()) }

enum Section: String, CaseIterable, Identifiable {
    case value = "Cuotas de valor", matches = "Partidos", tracking = "Seguimiento", settings = "Ajustes"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .value: return "sparkles"
        case .matches: return "sportscourt"
        case .tracking: return "chart.line.uptrend.xyaxis"
        case .settings: return "gearshape"
        }
    }
}

struct ContentView: View {
    @EnvironmentObject var model: AppModel
    @State private var section: Section? = .value

    var body: some View {
        NavigationSplitView {
            List(Section.allCases, selection: $section) { s in
                Label(s.rawValue, systemImage: s.icon).tag(s)
            }
            .navigationSplitViewColumnWidth(200)
        } detail: {
            VStack(alignment: .leading, spacing: 0) {
                if !model.error.isEmpty {
                    Text(model.error).foregroundStyle(.red).textSelection(.enabled).padding()
                }
                switch section ?? .value {
                case .value: PicksView()
                case .matches: MatchesView()
                case .tracking: TrackingView()
                case .settings: SettingsView()
                }
            }
            .navigationTitle((section ?? .value).rawValue)
            .toolbar {
                ToolbarItemGroup {
                    if model.busy {
                        ProgressView().controlSize(.small)
                        Text(model.status).font(.caption)
                    }
                    Text("Cuotas: \(model.requests)/250 este mes").font(.caption).foregroundStyle(.secondary)
                    Button("Actualizar cuotas") { Task { await model.refresh(includingOdds: true) } }
                        .disabled(model.busy)
                        .help("Gasta 5 peticiones (7 la primera vez)")
                }
            }
        }
    }
}

struct PicksView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        if model.picks.isEmpty {
            Text(model.priced.isEmpty
                 ? "Todavía no hay partidos con cuotas. Pon tus claves en Ajustes y pulsa «Actualizar cuotas»."
                 : "Ninguna cuota cumple tus filtros ahora mismo.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List(model.picks) { pick in
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(pick.home) – \(pick.away)").font(.headline)
                        Text("\(pick.league.name) · \(when(pick.kickoff))").font(.caption).foregroundStyle(.secondary)
                        Text(pick.selection.label)
                        Text("Modelo \(percent(pick.modelProbability)) · mercado \(percent(pick.marketProbability)) · estimada \(percent(pick.probability))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing) {
                        Text(decimal(pick.odds)).font(.title2.monospacedDigit())
                        Text(pick.bookmaker).font(.caption).foregroundStyle(.secondary)
                    }
                    Text("+" + percent(pick.edge)).font(.title3.bold()).foregroundStyle(.green)
                        .frame(width: 70, alignment: .trailing)
                    Button {
                        model.track(pick)
                    } label: {
                        Image(systemName: model.tracked.contains { $0.id == pick.id } ? "checkmark" : "plus")
                    }
                    .help("Anotar en Seguimiento, sin dinero")
                }
                .padding(.vertical, 6)
            }
        }
        if let date = model.oddsDate {
            Text("Cuotas del \(when(date)). Compruébalas en la casa antes de usarlas. El valor es una estimación, no una garantía.")
                .font(.caption).foregroundStyle(.secondary).padding(8)
        }
    }
}

struct MatchesView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        List {
            ForEach(model.priced) { item in
                DisclosureGroup {
                    Text("Goles esperados: \(decimal(item.goals.home)) – \(decimal(item.goals.away))")
                    ForEach(Selection.allCases, id: \.self) { s in
                        HStack {
                            Text(s.label).frame(width: 180, alignment: .leading)
                            Text(percent(item.probabilities[s] ?? 0)).frame(width: 60, alignment: .trailing)
                            ForEach(OddsPapi.bookmakers, id: \.self) { book in
                                Text("\(book): \(item.fixture.books[book]?[s].map(decimal) ?? "—")")
                                    .frame(width: 150, alignment: .trailing)
                            }
                        }
                        .monospacedDigit()
                    }
                } label: {
                    HStack {
                        Text("\(item.match.home.shortName) – \(item.match.away.shortName)")
                        if !item.reliable { Text("pocos datos").font(.caption).foregroundStyle(.orange) }
                        Spacer()
                        Text("\(item.match.league.name) · \(when(item.fixture.kickoff))").foregroundStyle(.secondary)
                    }
                }
            }
            if !model.unmatched.isEmpty {
                DisclosureGroup("Partidos sin emparejar (\(model.unmatched.count))") {
                    ForEach(model.unmatched, id: \.self) { Text($0).textSelection(.enabled) }
                }
            }
        }
    }
}

struct TrackingView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let settled = model.tracked.filter { $0.won != nil }
        let profit = settled.reduce(0.0) { $0 + ($1.won == true ? $1.pick.odds - 1 : -1) }
        VStack(alignment: .leading) {
            Text(settled.isEmpty
                 ? "Sin pronósticos resueltos todavía."
                 : "Resueltos: \(settled.count) · aciertos: \(settled.filter { $0.won == true }.count) · balance con 1 unidad por pronóstico: \(decimal(profit)) (\(percent(profit / Double(settled.count))))")
            if let r = model.reliability {
                Text("Prueba del modelo sobre \(r.matches) partidos recientes (error 1X2, menor es mejor): \(String(format: "%.3f", r.modelScore)) frente a \(String(format: "%.3f", r.baselineScore)) sin modelo.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            List(model.tracked) { item in
                HStack {
                    Image(systemName: item.won == nil ? "clock" : item.won == true ? "checkmark.circle.fill" : "xmark.circle.fill")
                        .foregroundStyle(item.won == nil ? Color.secondary : item.won == true ? Color.green : Color.red)
                    VStack(alignment: .leading) {
                        Text("\(item.pick.home) – \(item.pick.away): \(item.pick.selection.label)")
                        Text("\(when(item.pick.kickoff)) · \(item.pick.bookmaker) a \(decimal(item.pick.odds))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { model.remove(item) } label: { Image(systemName: "trash") }
                }
            }
        }
        .padding()
    }
}

struct SettingsView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Form {
            SwiftUI.Section("Claves (se guardan en el llavero de tu Mac)") {
                SecureField("football-data.org", text: $model.statsKey)
                SecureField("OddsPapi", text: $model.oddsKey)
                Button("Guardar claves") { model.saveKeys() }
            }
            SwiftUI.Section("Filtros") {
                slider("Valor mínimo", $model.settings.minEdge, 0...0.25)
                slider("Probabilidad mínima", $model.settings.minProbability, 0.1...0.8)
                slider("Peso del modelo frente al mercado", $model.settings.modelWeight, 0...1)
                HStack {
                    Text("Cuota máxima: \(decimal(model.settings.maxOdds))").frame(width: 280, alignment: .leading)
                    Slider(value: $model.settings.maxOdds, in: 1.5...15)
                }
            }
            SwiftUI.Section {
                Text("Para mayores de 18. Apostar puede crear adicción; si deja de ser un juego, pide ayuda en jugarbien.es.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func slider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        HStack {
            Text("\(title): \(percent(value.wrappedValue))").frame(width: 280, alignment: .leading)
            Slider(value: value, in: range)
        }
    }
}
