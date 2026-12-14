import SwiftUI

private struct HeatmapDay: Identifiable, Hashable {
    let date: Date
    let count: Int
    var id: Date { date }
}

struct ActivityHeatmapView: View {
    let items: [CollectedItem]

    @State private var selectedDay: HeatmapDay?

    private let columnsCount = 12
    private let rowsCount = 7

    private var stats: (total: Int, sourcesAndTags: Int, activeDays: Int) {
        let calendar = Calendar.current
        let platforms = Set(items.map(\.platform))
        let tags = Set(items.flatMap { $0.hashtags.map { $0.lowercased() } })
        let days = Set(items.map { calendar.startOfDay(for: $0.createdAt) })
        return (items.count, platforms.count + tags.count, days.count)
    }

    private var gridColumns: [[HeatmapDay]] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let countsByDay = Dictionary(grouping: items) { calendar.startOfDay(for: $0.createdAt) }
            .mapValues(\.count)

        let totalDays = columnsCount * rowsCount
        guard let startDate = calendar.date(byAdding: .day, value: -(totalDays - 1), to: today) else {
            return []
        }

        var result: [[HeatmapDay]] = []
        for col in 0..<columnsCount {
            var week: [HeatmapDay] = []
            for row in 0..<rowsCount {
                let offset = col * rowsCount + row
                let day = calendar.date(byAdding: .day, value: offset, to: startDate) ?? today
                week.append(HeatmapDay(date: day, count: countsByDay[day] ?? 0))
            }
            result.append(week)
        }
        return result
    }

    private var monthLabels: [(column: Int, label: String)] {
        let cols = gridColumns
        let calendar = Calendar.current
        var labels: [(Int, String)] = []
        var lastMonth = -1
        for (idx, week) in cols.enumerated() {
            guard let first = week.first else { continue }
            let month = calendar.component(.month, from: first.date)
            if month != lastMonth {
                labels.append((idx, "\(month)月"))
                lastMonth = month
            }
        }
        return labels
    }

    var body: some View {
        let summary = stats
        let cols = gridColumns

        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 0) {
                statMetric(value: summary.total, label: "总收藏")
                statMetric(value: summary.sourcesAndTags, label: "来源/标签")
                statMetric(value: summary.activeDays, label: "活跃天数")
            }

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    ForEach(0..<cols.count, id: \.self) { colIdx in
                        VStack(spacing: 4) {
                            ForEach(cols[colIdx]) { day in
                                heatmapCell(day)
                            }
                        }
                    }
                }

                HStack {
                    ForEach(monthLabels, id: \.column) { entry in
                        Text(entry.label)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                        if entry.column != monthLabels.last?.column {
                            Spacer()
                        }
                    }
                }
                .padding(.top, 2)

                if let selectedDay {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(AppPalette.sageLevel(for: max(selectedDay.count, 1)))
                            .frame(width: 6, height: 6)
                        Text("\(Self.dayFormatter.string(from: selectedDay.date)) · \(selectedDay.count) 条收藏")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 2)
                }
            }
            .padding(12)
            .background(
                AppPalette.cardSurface,
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(AppPalette.hairline, lineWidth: 0.75)
            )
        }
    }

    private func statMetric(value: Int, label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("\(value)")
                .font(.title3.weight(.semibold).monospacedDigit())
                .foregroundStyle(.primary)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func heatmapCell(_ day: HeatmapDay) -> some View {
        let isSelected = selectedDay?.date == day.date
        return Button {
            selectedDay = isSelected ? nil : day
        } label: {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(AppPalette.sageLevel(for: day.count))
                .aspectRatio(1, contentMode: .fit)
                .overlay(
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .stroke(AppPalette.inkAccent, lineWidth: isSelected ? 1.5 : 0)
                )
        }
        .buttonStyle(.plain)
    }

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()
}
