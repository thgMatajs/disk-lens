import Charts
import DiskLensCore
import SwiftUI

struct HistoryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette
    @State private var hoveredDate: Date?

    var body: some View {
        ScrollView {
            Page(title: "Histórico", subtitle: "Cada varredura vira um ponto; fica tudo neste Mac") { EmptyView() } content: {
                Card {
                    VStack(alignment: .leading, spacing: Spacing.lg) {
                        Text(headline).font(.section)
                        if model.snapshots.count > 1 { chart } else {
                            Text("O gráfico aparece a partir da segunda varredura.").foregroundStyle(palette.inkMuted)
                        }
                    }
                }
                if !model.changes.isEmpty {
                    Card {
                        VStack(alignment: .leading, spacing: Spacing.md) {
                            Text("Entre as duas últimas varreduras").font(.section)
                            ForEach(model.changes.prefix(30)) { ChangeRow(change: $0) }
                        }
                    }
                }
                Card {
                    VStack(alignment: .leading, spacing: Spacing.md) {
                        Text("Limpezas feitas").font(.section)
                        if model.records.isEmpty { Text("Nenhuma limpeza ainda.").foregroundStyle(palette.inkMuted) }
                        ForEach(model.records.reversed()) { RecordRow(record: $0) }
                    }
                }
            }
            .padding(.bottom, Spacing.xxxl)
        }
    }

    private var hovered: Snapshot? {
        hoveredDate.flatMap { date in
            model.snapshots.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
        }
    }

    private var headline: String {
        guard let shown = hovered ?? model.snapshots.last else { return "Espaço usado" }
        return "\(shown.volume.used.bytes) usados em \(shown.date.dayAndTime)"
    }

    private var chart: some View {
        Chart {
            ForEach(model.snapshots) { snapshot in
                LineMark(x: .value("Data", snapshot.date), y: .value("Usado", Double(snapshot.volume.used) / 1e9))
                    .foregroundStyle(palette.series[0])
                    .lineStyle(StrokeStyle(lineWidth: 2))
                PointMark(x: .value("Data", snapshot.date), y: .value("Usado", Double(snapshot.volume.used) / 1e9))
                    .foregroundStyle(palette.series[0])
                    .symbolSize(64)
            }
            if let hovered {
                RuleMark(x: .value("Data", hovered.date)).foregroundStyle(palette.inkMuted.opacity(0.5)).lineStyle(StrokeStyle(lineWidth: 1))
            }
        }
        .chartXSelection(value: $hoveredDate)
        .chartYScale(domain: 0 ... Double(model.volume.total) / 1e9)
        .chartYAxis {
            AxisMarks { value in
                AxisGridLine().foregroundStyle(palette.outline.opacity(0.4))
                AxisValueLabel { Text("\(value.as(Int.self) ?? 0) GB").font(.caption).foregroundStyle(palette.inkMuted) }
            }
        }
        .chartXAxis { AxisMarks { _ in AxisValueLabel().font(.caption).foregroundStyle(palette.inkMuted) } }
        .frame(height: 220)
    }
}

private struct RecordRow: View {
    @Environment(\.palette) private var palette
    let record: CleanupRecord

    var body: some View {
        DisclosureGroup {
            ForEach(record.outcomes) { outcome in
                HStack {
                    Text(outcome.path.shortPath).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Text(outcome.detail).foregroundStyle(palette.inkMuted).lineLimit(1)
                    Text(outcome.size.bytes).monospacedDigit().frame(width: 84, alignment: .trailing)
                }
                .font(.caption)
                .padding(.vertical, 2)
            }
        } label: {
            HStack {
                Text(record.date.dayAndTime)
                Text(record.outcomes.count == 1 ? "1 item" : "\(record.outcomes.count) itens").foregroundStyle(palette.inkMuted)
                Spacer()
                Text("\(max(0, record.measuredGain).bytes) medidos").font(.bodyStrong)
            }
        }
    }
}
