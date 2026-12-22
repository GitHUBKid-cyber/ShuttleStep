// The results screen: stats, coaching tips, heatmap, speed chart and skeleton replay.

import Charts
import SwiftUI

struct ResultsView: View {
    @EnvironmentObject private var store: AnalysisStore
    let record: AnalysisRecord

    private var stats: FootworkStats { record.stats }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                card {
                    Text(record.videoName).font(.headline)
                    Text(record.createdAt.formatted(date: .long, time: .shortened))
                        .font(.subheadline).foregroundStyle(.secondary)
                    if stats.trackedPct < 60 {
                        Text("We lost track of the player in \(100 - stats.trackedPct)% of the video, so these numbers are less reliable. Try a clip where the whole body stays in view.")
                            .font(.footnote)
                            .padding(10)
                            .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
                    }
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        StatTile(value: "\(fmt(stats.distanceM)) m", label: "Distance covered (est.)")
                        StatTile(value: "\(fmt(stats.avgSpeed)) m/s", label: "Average moving speed")
                        StatTile(value: "\(fmt(stats.topSpeed)) m/s", label: "Top speed")
                        StatTile(value: "\(stats.movingPct)%", label: "Time moving")
                        StatTile(value: "\(stats.lunges)", label: lungeLabel)
                        StatTile(value: stats.recoveryS.map { "\(fmt($0)) s" } ?? "–", label: "Avg. recovery to base")
                    }
                }

                card {
                    Text("Coaching tips").font(.title3.bold())
                    ForEach(record.tips, id: \.self) { tip in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(tip.kind == .good ? "STRENGTH" : "WORK ON")
                                .font(.caption.bold())
                                .foregroundStyle(tip.kind == .good ? Theme.green : .orange)
                            Text(tip.text).font(.subheadline)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                        .background(tip.kind == .good ? Theme.goodBackground : Theme.workBackground,
                                    in: RoundedRectangle(cornerRadius: 10))
                    }
                }

                card {
                    Text("Where you spent your time").font(.title3.bold())
                    HeatmapView(positions: record.chart.knownPositions)
                        .frame(height: 320)
                    Text("A bird's-eye view of the court, net at the top. The + is your base, the spot you kept returning to. Red areas are where you spent the most time.")
                        .font(.footnote).foregroundStyle(.secondary)
                    ForEach(["front", "middle", "back", "left", "right"], id: \.self) { zone in
                        ZoneBar(name: zone.capitalized, percent: stats.zones[zone] ?? 0)
                    }
                }

                card {
                    Text("Speed through the clip").font(.title3.bold())
                    SpeedChart(chart: record.chart).frame(height: 180)
                    Text("Peaks are fast movements; flat stretches are rests between rallies.")
                        .font(.footnote).foregroundStyle(.secondary)
                }

                card {
                    Text("Skeleton replay").font(.title3.bold())
                    if let url = store.videoURL(for: record), let replay = store.replay(for: record) {
                        ReplayView(url: url, replay: replay,
                                   videoSize: CGSize(width: record.videoWidth, height: record.videoHeight))
                        Text("\(stats.trackedPct)% of frames tracked over \(fmt(stats.durationS)) s.")
                            .font(.footnote).foregroundStyle(.secondary)
                    } else {
                        Text("The video for this match is on another phone, so the replay isn't available here. Your stats are saved in your account.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            .padding()
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Your results")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var lungeLabel: String {
        if let angle = stats.lungeKneeAngle { return "Lunges (knee \(Int(angle.rounded()))°)" }
        return "Lunges"
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12, content: content)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14))
    }
}

struct StatTile: View {
    let value: String
    let label: String

    var body: some View {
        VStack(spacing: 4) {
            Text(value).font(.title2.bold()).foregroundStyle(Theme.green).minimumScaleFactor(0.6).lineLimit(1)
            Text(label).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, minHeight: 70)
        .padding(8)
        .background(Theme.goodBackground.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
    }
}

struct ZoneBar: View {
    let name: String
    let percent: Int

    var body: some View {
        HStack {
            Text(name).font(.subheadline).frame(width: 64, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(.systemGray5))
                    Capsule().fill(Theme.green).frame(width: geo.size.width * CGFloat(percent) / 100)
                }
            }
            .frame(height: 10)
            Text("\(percent)%").font(.subheadline).monospacedDigit().frame(width: 44, alignment: .trailing)
        }
    }
}

struct SpeedChart: View {
    let chart: ChartData

    struct Point: Identifiable {
        let id: Int
        let time: Double
        let speed: Double
    }

    private var points: [Point] {
        zip(chart.times, chart.speed).enumerated().map { Point(id: $0.offset, time: $0.element.0, speed: $0.element.1) }
    }

    var body: some View {
        Chart(points) { point in
            AreaMark(x: .value("Time (s)", point.time), y: .value("Speed (m/s)", point.speed))
                .foregroundStyle(Theme.green.opacity(0.25))
            LineMark(x: .value("Time (s)", point.time), y: .value("Speed (m/s)", point.speed))
                .foregroundStyle(Theme.green)
                .lineStyle(StrokeStyle(lineWidth: 1.4))
        }
        .chartXAxisLabel("Time in video (s)")
        .chartYAxisLabel("Speed (m/s)")
    }
}

/// Where the player spent their time, seen from above with the net at the top.
struct HeatmapView: View {
    let positions: [(x: Double, y: Double)]
    private let bins = 20

    var body: some View {
        let reach = Self.reach(positions)
        let counts = Self.histogram(positions, bins: bins, reach: reach)
        let peak = max(1, counts.flatMap { $0 }.max() ?? 1)

        VStack(spacing: 4) {
            Text("Net").font(.caption).foregroundStyle(.secondary)
            Canvas { context, size in
                let side = min(size.width, size.height)
                let origin = CGPoint(x: (size.width - side) / 2, y: (size.height - side) / 2)
                let cell = side / CGFloat(bins)
                context.fill(Path(CGRect(origin: origin, size: CGSize(width: side, height: side))), with: .color(.white))
                for column in 0..<bins {
                    for row in 0..<bins {
                        let value = (Double(counts[column][row]) / Double(peak)).squareRoot()
                        guard value > 0 else { continue }
                        // Row 0 is nearest the net, drawn at the top.
                        let rect = CGRect(x: origin.x + CGFloat(column) * cell, y: origin.y + CGFloat(row) * cell,
                                          width: cell + 0.5, height: cell + 0.5)
                        context.fill(Path(rect), with: .color(Self.color(value)))
                    }
                }
                context.stroke(Path(CGRect(origin: origin, size: CGSize(width: side, height: side))),
                               with: .color(Color(.systemGray4)), lineWidth: 1)
                // The base, where the player kept returning to.
                let center = CGPoint(x: origin.x + side / 2, y: origin.y + side / 2)
                var plus = Path()
                plus.move(to: CGPoint(x: center.x - 9, y: center.y)); plus.addLine(to: CGPoint(x: center.x + 9, y: center.y))
                plus.move(to: CGPoint(x: center.x, y: center.y - 9)); plus.addLine(to: CGPoint(x: center.x, y: center.y + 9))
                context.stroke(plus, with: .color(Theme.dark), lineWidth: 2.5)
                context.draw(Text("base").font(.caption).foregroundStyle(Theme.dark),
                             at: CGPoint(x: center.x + 12, y: center.y - 12), anchor: .leading)
            }
            Text("Back of court").font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 6) {
                Text("less time").font(.caption2).foregroundStyle(.secondary)
                LinearGradient(colors: (0...4).map { Self.color(Double($0) / 4) }, startPoint: .leading, endPoint: .trailing)
                    .frame(height: 8).clipShape(Capsule())
                Text("more time").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    /// How far from base the picture reaches, in metres (2 to 4 m, like the website).
    static func reach(_ positions: [(x: Double, y: Double)]) -> Double {
        let distances = positions.flatMap { [abs($0.x), abs($0.y)] }
        let p = nanPercentile(distances, 98)
        return p.isNaN ? 2 : min(4, max(2, p + 0.3))
    }

    /// counts[column][row]: column 0 is the left edge, row 0 is the net side.
    static func histogram(_ positions: [(x: Double, y: Double)], bins: Int, reach: Double) -> [[Int]] {
        var counts = Array(repeating: Array(repeating: 0, count: bins), count: bins)
        for p in positions {
            // Positions toward the net are negative.
            let column = Int(((p.x + reach) / (2 * reach) * Double(bins)).rounded(.down))
            let row = Int(((p.y + reach) / (2 * reach) * Double(bins)).rounded(.down))
            if (0..<bins).contains(column), (0..<bins).contains(row) { counts[column][row] += 1 }
        }
        return counts
    }

    /// Yellow (a little time) to dark red (a lot), like the website's heatmap.
    static func color(_ value: Double) -> Color {
        let stops: [(Double, Double, Double)] = [(1, 1, 0.8), (1, 0.85, 0.46), (0.99, 0.55, 0.24), (0.89, 0.1, 0.11), (0.5, 0, 0.15)]
        let v = min(1, max(0, value)) * Double(stops.count - 1)
        let i = min(Int(v), stops.count - 2)
        let t = v - Double(i)
        let a = stops[i], b = stops[i + 1]
        return Color(red: a.0 + (b.0 - a.0) * t, green: a.1 + (b.1 - a.1) * t, blue: a.2 + (b.2 - a.2) * t)
    }
}
