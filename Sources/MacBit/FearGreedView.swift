import SwiftUI

/// A five band gauge with today's reading, plus the last fortnight as a line.
///
/// Deliberately small: the index is one number and one shape, and the HUD has no room
/// for a chart with axes. The bands are the scale's own five steps, so the colour is
/// carrying information here rather than decoration.
struct FearGreedView: View {
    let points: [FngPoint]

    private var latest: FngPoint? { points.last }

    var body: some View {
        if let latest {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("FEAR & GREED")
                        .font(Theme.chartTitle)
                        .foregroundStyle(.secondary)
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text("\(latest.value)")
                            .font(Theme.miniValue)
                            .monospacedDigit()
                            .foregroundStyle(latest.color)
                        Text(latest.label)
                            .font(Theme.axis)
                            .foregroundStyle(latest.color)
                            .lineLimit(1)
                    }
                }
                .layoutPriority(1)

                gauge(value: latest.value)
                    .frame(height: 8)

                sparkline
                    .frame(width: 74, height: 20)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .help(historyHelp)
        }
    }

    /// Five equal bands with a marker at the value. The marker is primary-coloured so
    /// it reads on both light and dark surfaces without a second review pass.
    private func gauge(value: Int) -> some View {
        GeometryReader { geo in
            let width = max(geo.size.width, 1)
            let fraction = CGFloat(max(0, min(100, value))) / 100
            ZStack(alignment: .leading) {
                HStack(spacing: 1) {
                    ForEach(0..<5, id: \.self) { band in
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(bandColor(band).opacity(0.85))
                    }
                }
                Capsule()
                    .fill(Color.primary)
                    .frame(width: 2, height: 12)
                    .offset(x: max(0, min(width - 2, width * fraction)))
            }
        }
    }

    private var sparkline: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let height = geo.size.height
            let step = points.count > 1 ? width / CGFloat(points.count - 1) : width
            Path { path in
                for (index, point) in points.enumerated() {
                    let x = CGFloat(index) * step
                    let y = height - height * CGFloat(max(0, min(100, point.value))) / 100
                    if index == 0 {
                        path.move(to: CGPoint(x: x, y: y))
                    } else {
                        path.addLine(to: CGPoint(x: x, y: y))
                    }
                }
            }
            .stroke(Color.secondary.opacity(0.75), style: StrokeStyle(lineWidth: 1, lineJoin: .round))
        }
    }

    private func bandColor(_ band: Int) -> Color {
        switch band {
        case 0: return Color(red: 0.85, green: 0.26, blue: 0.24)
        case 1: return Color(red: 0.93, green: 0.51, blue: 0.20)
        case 2: return Color(red: 0.85, green: 0.75, blue: 0.25)
        case 3: return Color(red: 0.42, green: 0.75, blue: 0.35)
        default: return Color(red: 0.20, green: 0.68, blue: 0.40)
        }
    }

    /// Older first, so hovering gives the fortnight in the order it happened.
    private var historyHelp: String {
        let series = points.map { "\($0.value)" }.joined(separator: " \u{00B7} ")
        guard let latest else { return series }
        return "\(latest.label) today \u{00B7} last \(points.count) days: \(series)"
    }
}
