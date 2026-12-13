import SwiftUI

extension Store {
    /// The last `weeks` weeks of day results for the consistency heatmap, Monday-aligned, oldest
    /// first, ending on Sunday of this week (days still to come are `Consistency.future`).
    func heatValues(weeks: Int = Consistency.weeks) -> [Int] {
        let t = Dates.todayKey()
        let start = Dates.add(weekKeys(t)[0], -(weeks - 1) * 7)
        return (0..<(weeks * 7)).map { i in
            let k = Dates.add(start, i)
            if k > t { return Consistency.future }
            if isRest(k) { return Consistency.rest }
            return score(k) ?? Consistency.none
        }
    }
}

/// Journey: the last 16 weeks as one dot grid, so a streak (or a gap) shows at a glance.
struct ConsistencyCard: View {
    @Environment(Store.self) private var store

    var body: some View {
        let values = store.heatValues()
        let kept = Consistency.keptCount(values)
        let logged = values.filter { $0 >= 0 }.count
        Card {
            HStack(alignment: .firstTextBaseline) {
                Text("Last 16 weeks").font(.headline).foregroundStyle(T.fg)
                Spacer()
                Text("\(values.filter { $0 >= 60 }.count) productive days").font(.subheadline).foregroundStyle(T.muted).monospacedDigit()
            }
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .trailing, spacing: 0) {
                    ForEach(["M", "", "W", "", "F", "", "S"].indices, id: \.self) { i in
                        Text(["M", "", "W", "", "F", "", "S"][i])
                            .font(.system(size: 9, weight: .semibold)).foregroundStyle(T.dim)
                            .frame(maxHeight: .infinity)
                    }
                }
                .frame(width: 10)
                ConsistencyGrid(values: values)
            }
            .frame(height: 128)
            HStack {
                Text("16 weeks ago"); Spacer(); Text("This week")
            }
            .font(.caption2).foregroundStyle(T.dim)
            if logged > 0 {
                Text("\(Int((Double(kept) / Double(logged) * 100).rounded()))% of logged days were productive or rest days.")
                    .font(.footnote).foregroundStyle(T.muted)
            }
        }
    }
}
