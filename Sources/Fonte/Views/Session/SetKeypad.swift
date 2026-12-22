import SwiftUI
import FonteKit

/// La case qu'on remplit dans une série.
enum SetInput: Hashable {
    case weight, reps
}

/// La série et la case ouvertes dans le pavé.
struct KeypadTarget: Identifiable, Equatable {
    var setId: Int64
    var input: SetInput
    var id: String { "\(setId)-\(input)" }
}

/// Le pavé de la séance : gros chiffres, ±charge, ±1 rep, « Suivant » et « Valider la série ».
/// Il est posé en bas de la séance (pas dans une feuille), la séance visible au-dessus ; chaque touche enregistre
/// tout de suite.
struct SetKeypad: View {
    let entry: EntryDetail
    @Binding var target: KeypadTarget?
    var onCheck: (WorkoutSet) -> Void

    /// Ce qu'on tape ; « fresh » : la prochaine touche remplace la valeur au lieu de s'y ajouter.
    @State private var buffer = ""
    @State private var fresh = true
    /// Compte les appuis sur ±, pour la vibration.
    @State private var steps = 0

    private var service: WorkoutService { WorkoutService() }
    private var hasWeight: Bool { entry.kind.columns.weight != nil }
    private var set: WorkoutSet? { entry.sets.first { $0.id == target?.setId } }
    private var input: SetInput { target?.input ?? .reps }
    private var allowsDecimal: Bool { input == .weight }
    private var step: Double {
        guard input == .weight else { return entry.kind == .time ? 5 : 1 }
        return entry.exercise.incrementKg > 0 ? entry.exercise.incrementKg : 2.5
    }

    var body: some View {
        VStack(spacing: 10) {
            header
            HStack(spacing: 10) {
                if hasWeight { cell(.weight, title: entry.kind.columns.weight ?? "kg", value: set?.weight) }
                cell(.reps, title: entry.kind.columns.reps, value: set?.reps.map(Double.init))
            }
            HStack(spacing: 10) {
                stepButton(-step)
                stepButton(step)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(["1", "2", "3", "4", "5", "6", "7", "8", "9"], id: \.self) { digit in
                    key(digit) { type(digit) }
                }
                key(",", enabled: allowsDecimal) { comma() }
                key("0") { type("0") }
                key(symbol: "delete.left") { erase() }
            }
            HStack(spacing: 10) {
                Button { next() } label: {
                    Text("Suivant").frame(maxWidth: .infinity).frame(height: 44)
                }
                .buttonStyle(.bordered)
                Button { validate() } label: {
                    Text(set?.isDone == true ? "Série faite" : "Valider la série").bold().frame(maxWidth: .infinity).frame(height: 44)
                }
                .buttonStyle(.borderedProminent)
                .tint(set?.isDone == true ? .green : .fonteFill)
            }
            .font(.headline)
        }
        .padding(.horizontal)
        .padding(.top, 12)
        .onChange(of: target) { _, _ in buffer = ""; fresh = true }
        .sensoryFeedback(.selection, trigger: buffer)
        .sensoryFeedback(.selection, trigger: steps)
    }

    private var header: some View {
        let number = set.flatMap { current in entry.workingSets.firstIndex { $0.id == current.id } }.map { $0 + 1 }
        return HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.exercise.name).font(.headline).lineLimit(1)
                Text(number.map { "Série \($0)" } ?? (set?.type.label ?? "Série")).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button { target = nil } label: { Image(systemName: "keyboard.chevron.compact.down").font(.title3).frame(minWidth: 44, minHeight: 44).contentShape(.rect) }
                .accessibilityLabel("Fermer le pavé")
        }
    }

    private func cell(_ kind: SetInput, title: String, value: Double?) -> some View {
        let active = input == kind
        let shown = active && !fresh ? (buffer.isEmpty ? "0" : buffer) : value.map { Format.number($0) } ?? "–"
        return Button { target?.input = kind } label: {
            VStack(spacing: 2) {
                Text(shown).font(.system(size: 28, weight: .bold, design: .rounded)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.5)
                Text(title).font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(active ? Color.fonte : .clear, lineWidth: 2)
            }
        }
        .buttonStyle(.plain)
    }

    private func stepButton(_ delta: Double) -> some View {
        let unit = input == .weight ? " kg" : entry.kind == .time ? " s" : ""
        return Button { change(by: delta) } label: {
            Text("\(delta > 0 ? "+" : "−")\(Format.number(abs(delta)))\(unit)")
                .font(.title3.weight(.semibold)).monospacedDigit()
                .frame(maxWidth: .infinity).frame(height: 40)
        }
        .buttonStyle(.bordered)
    }

    private func key(_ label: String = "", symbol: String? = nil, enabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Group {
                if let symbol { Image(systemName: symbol) } else { Text(label) }
            }
            .font(.title2.weight(.medium))
            .frame(maxWidth: .infinity).frame(height: 44)
            .background(Color(.secondarySystemFill), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.3)
    }

    // MARK: Saisie

    private var currentValue: Double? {
        input == .weight ? set?.weight : set?.reps.map(Double.init)
    }

    private func apply(_ value: Double?) {
        guard var updated = set else { return }
        switch input {
        case .weight: updated.weight = value
        case .reps: updated.reps = value.map { Int($0.rounded()) }
        }
        attempt { try service.save(updated) }
    }

    private func parse(_ text: String) -> Double? {
        Double(text.replacingOccurrences(of: ",", with: "."))
    }

    private func type(_ digit: String) {
        if fresh { buffer = ""; fresh = false }
        guard buffer.count < 6 else { return }
        if buffer == "0" { buffer = "" }
        buffer += digit
        apply(parse(buffer))
    }

    private func comma() {
        guard allowsDecimal, !buffer.contains(",") else { return }
        if fresh { buffer = "0"; fresh = false }
        if buffer.isEmpty { buffer = "0" }
        buffer += ","
    }

    private func erase() {
        if fresh {
            buffer = currentValue.map { Format.number($0, maxDecimals: 2) } ?? ""
            fresh = false
        }
        guard !buffer.isEmpty else { return }
        buffer.removeLast()
        apply(buffer.isEmpty ? nil : parse(buffer))
    }

    private func change(by delta: Double) {
        let value = max(0, (currentValue ?? 0) + delta)
        apply(value)
        buffer = ""
        fresh = true
        steps += 1
    }

    /// Charge, puis reps, puis la série suivante.
    private func next() {
        guard let set else { target = nil; return }
        if input == .weight {
            target = KeypadTarget(setId: set.id ?? 0, input: .reps)
            return
        }
        guard let index = entry.sets.firstIndex(where: { $0.id == set.id }), index + 1 < entry.sets.count,
              let nextId = entry.sets[index + 1].id else { target = nil; return }
        target = KeypadTarget(setId: nextId, input: hasWeight ? .weight : .reps)
    }

    /// Coche la série (le repos démarre), puis passe à la prochaine pas faite. Sans reps, on les demande d'abord.
    private func validate() {
        guard let set else { return }
        if !set.isDone, !set.hasReps {
            target = KeypadTarget(setId: set.id ?? 0, input: .reps)
            return
        }
        if !set.isDone, let updated = try? service.toggle(set) { onCheck(updated) }
        let after = entry.sets.drop { $0.id != set.id }.dropFirst()
        if let next = after.first(where: { !$0.isDone }), let id = next.id {
            target = KeypadTarget(setId: id, input: hasWeight ? .weight : .reps)
        } else {
            target = nil
        }
    }
}
