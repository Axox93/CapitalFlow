import WidgetKit
import SwiftUI

struct CapitalEntry: TimelineEntry {
    var date: Date
    var cents: Int64?
    var updated: Date?
}
struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> CapitalEntry { CapitalEntry(date: Date(), cents: nil, updated: nil) }
    func getSnapshot(in context: Context, completion: @escaping (CapitalEntry) -> Void) { completion(read()) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<CapitalEntry>) -> Void) { completion(Timeline(entries: [read()], policy: .after(Date().addingTimeInterval(3600)))) }
    private func read() -> CapitalEntry {
        let d = UserDefaults(suiteName: "group.fr.capitalflow.shared")
        return CapitalEntry(date: Date(), cents: d?.bool(forKey: "available") == true ? (d?.object(forKey: "gross") as? NSNumber)?.int64Value : nil, updated: d?.object(forKey: "updated") as? Date)
    }
}
struct CapitalWidgetView: View {
    var entry: CapitalEntry
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("CapitalFlow", systemImage: "chart.bar.fill").font(.headline).foregroundStyle(.green)
            Text("Patrimoine total").font(.caption).foregroundStyle(.secondary)
            if let cents = entry.cents {
                Text((Decimal(cents) / 100).formatted(.currency(code: "EUR").locale(Locale(identifier: "fr_FR")))).font(.title2.bold()).minimumScaleFactor(0.5).privacySensitive()
                if let date = entry.updated { Text(date, style: .date).font(.caption2).foregroundStyle(.secondary) }
            } else { Text("Ouvrez les réglages pour autoriser le widget.").font(.caption) }
        }.containerBackground(for: .widget) { Color(uiColor: .systemBackground) }.widgetURL(URL(string: "capitalflow://accueil"))
    }
}
@main struct CapitalFlowWidget: Widget {
    var body: some WidgetConfiguration { StaticConfiguration(kind: "CapitalFlowPatrimoine", provider: Provider()) { CapitalWidgetView(entry: $0) }.configurationDisplayName("Votre patrimoine").description("Un aperçu facultatif de votre patrimoine global.").supportedFamilies([.systemSmall, .systemMedium]) }
}
