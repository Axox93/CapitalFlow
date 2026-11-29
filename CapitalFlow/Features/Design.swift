import SwiftUI
import Charts

enum Theme {
    static let green = Color(red: 0.0, green: 0.67, blue: 0.32)
    static let navy = Color(red: 0.035, green: 0.10, blue: 0.22)
    static let palette: [Color] = [green, .blue, .purple, .orange, .cyan, .pink, .indigo]
    static func color(_ name: String) -> Color { name == "blue" ? .blue : name == "orange" ? .orange : name == "purple" ? .purple : green }
}
struct Card<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 16) { content }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
            .background(.background, in: RoundedRectangle(cornerRadius: 22)).overlay { RoundedRectangle(cornerRadius: 22).stroke(.primary.opacity(0.05)) }.shadow(color: .black.opacity(0.035), radius: 12, y: 4)
    }
}
struct Canvas<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View { ScrollView { VStack(spacing: 16) { content }.padding(16).padding(.bottom, 16) }.scrollDismissesKeyboard(.interactively).background(Color(uiColor: .systemGroupedBackground)) }
}
struct Metric: View {
    var title: String; var value: String; var symbol: String
    var body: some View { HStack(spacing: 14) { Image(systemName: symbol).font(.title2).foregroundStyle(Theme.green).frame(width: 46, height: 46).background(Theme.green.opacity(0.09), in: RoundedRectangle(cornerRadius: 14)); VStack(alignment: .leading, spacing: 5) { Text(title).font(.subheadline).foregroundStyle(.secondary); Text(value).font(.title3.bold()).contentTransition(.numericText()) }; Spacer() } }
}
struct AmountField: View {
    var title: String
    @Binding var text: String
    var body: some View { TextField(title, text: $text).keyboardType(.numbersAndPunctuation).monospacedDigit() }
}
struct MonthPicker: View {
    @Binding var month: Date
    var body: some View { HStack { Button("Mois précédent", systemImage: "chevron.left") { month = month.addingMonths(-1) }.labelStyle(.iconOnly); Spacer(); Text(month.monthLabel.capitalized).font(.headline); Spacer(); Button("Mois suivant", systemImage: "chevron.right") { month = month.addingMonths(1) }.labelStyle(.iconOnly) }.padding(12).background(.background, in: Capsule()) }
}
struct HistoryChart: View {
    @Environment(Store.self) private var store
    var points: [(Date, Int64)]
    @State private var selected: Date?
    var body: some View {
        VStack(alignment: .leading) {
            if let selected, let point = points.min(by: { abs($0.0.timeIntervalSince(selected)) < abs($1.0.timeIntervalSince(selected)) }) { Text("\(point.0.monthLabel) · \(store.money(point.1))").font(.caption).foregroundStyle(Theme.green) }
            Chart(Array(points.enumerated()), id: \.offset) { _, point in
                AreaMark(x: .value("Mois", point.0), y: .value("Euros", Double(point.1) / 100)).foregroundStyle(LinearGradient(colors: [Theme.green.opacity(0.25), Theme.green.opacity(0.01)], startPoint: .top, endPoint: .bottom)).interpolationMethod(.monotone)
                LineMark(x: .value("Mois", point.0), y: .value("Euros", Double(point.1) / 100)).foregroundStyle(Theme.green).interpolationMethod(.monotone)
                if let selected, Calendar.current.isDate(point.0, equalTo: selected, toGranularity: .month) { RuleMark(x: .value("Sélection", point.0)).foregroundStyle(.secondary.opacity(0.5)) }
            }.chartXSelection(value: $selected).chartYAxis(store.hidden ? .hidden : .automatic).frame(height: 190)
        }.accessibilityLabel("Évolution du patrimoine. Faites glisser pour sélectionner un mois.")
    }
}
