// Footwork analysis: turns tracked body points into stats and coaching tips.
// This is the same math as analysis.py on the website, rewritten in Swift so it runs on the phone.

import Foundation

/// Body points found in one video, one entry per sampled frame.
struct TrackingData {
    /// 33 body points per frame: x, y from 0 to 1 across the upright picture. NaN when no player was found.
    var points: [[Point2]]
    /// How sure the tracker is that each point is visible, 0 to 1.
    var visibility: [[Double]]
    /// The same 33 points in metres around the hips, used for joint angles.
    var world: [[Point3]]
    /// Seconds from the start of the video for each frame.
    var times: [Double]
    /// Size of the upright picture in pixels.
    var width: Double
    var height: Double
}

struct Point2: Equatable {
    var x: Double
    var y: Double
    static let missing = Point2(x: .nan, y: .nan)
    var isMissing: Bool { x.isNaN || y.isNaN }
    static func - (a: Point2, b: Point2) -> Point2 { Point2(x: a.x - b.x, y: a.y - b.y) }
    var length: Double { (x * x + y * y).squareRoot() }
}

struct Point3: Equatable {
    var x: Double
    var y: Double
    var z: Double
    static let missing = Point3(x: .nan, y: .nan, z: .nan)
    static func - (a: Point3, b: Point3) -> Point3 { Point3(x: a.x - b.x, y: a.y - b.y, z: a.z - b.z) }
    var length: Double { (x * x + y * y + z * z).squareRoot() }
    func dot(_ o: Point3) -> Double { x * o.x + y * o.y + z * o.z }
}

struct FootworkStats: Codable, Equatable {
    var durationS: Double
    var trackedPct: Int
    var distanceM: Double
    var avgSpeed: Double
    var topSpeed: Double
    var movingPct: Int
    var zones: [String: Int]
    var moves: Int
    var recoveryS: Double?
    var recoveryByDirection: [String: Double]
    var lunges: Int
    var lungeKneeAngle: Double?
    var stanceRatio: Double?
}

struct Tip: Codable, Equatable, Hashable {
    enum Kind: String, Codable { case good, work }
    var kind: Kind
    var text: String
}

/// What the charts need: speed through the clip and where the player stood, in metres from their base.
struct ChartData: Codable, Equatable {
    var times: [Double]
    var speed: [Double]
    /// Side-to-side position (metres, right is positive). NaN when unknown.
    var sideM: [Double]
    /// Front-to-back position (metres, toward the net is negative). NaN when unknown.
    var depthM: [Double]

    /// A smaller copy with at most `maxPoints` entries and no NaN values, small enough to save online.
    func shrunk(maxPoints: Int = 600) -> ChartData {
        let every = max(1, Int((Double(times.count) / Double(maxPoints)).rounded(.up)))
        var out = ChartData(times: [], speed: [], sideM: [], depthM: [])
        for i in stride(from: 0, to: times.count, by: every) {
            out.times.append(round2(times[i]))
            out.speed.append(speed[i].isNaN ? 0 : round2(speed[i]))
            out.sideM.append(sideM[i].isNaN ? 999 : round2(sideM[i]))
            out.depthM.append(depthM[i].isNaN ? 999 : round2(depthM[i]))
        }
        return out
    }

    /// Positions that are known, for the heatmap.
    var knownPositions: [(x: Double, y: Double)] {
        zip(sideM, depthM).compactMap { x, y in
            (x.isNaN || y.isNaN || abs(x) > 100 || abs(y) > 100) ? nil : (x, y)
        }
    }
}

enum AnalysisError: LocalizedError {
    case noPlayer
    var errorDescription: String? {
        "We couldn't find a player in this video. Make sure their whole body is in view."
    }
}

enum FootworkAnalysis {
    // MediaPipe body point numbers.
    static let nose = 0
    static let leftShoulder = 11, rightShoulder = 12
    static let leftHip = 23, rightHip = 24
    static let leftKnee = 25, rightKnee = 26
    static let leftAnkle = 27, rightAnkle = 28
    static let leftHeel = 29, rightHeel = 30
    static let feet = [leftAnkle, rightAnkle, leftHeel, rightHeel]

    // The nose sits at about 91% of a person's standing height.
    static let noseHeightRatio = 0.91
    // The hip joints sit at about 50% of standing height, measured to the ankles and heels.
    static let hipHeightRatio = 0.50
    // How wide a phone's main camera sees in landscape video (about 68 degrees on most phones).
    static let cameraFOVDegrees = 68.0
    // Gaps in tracking shorter than this are filled in; longer gaps stay empty.
    static let maxGapS = 0.5
    // Foot movement slower than this is treated as standing still (tracking wobble).
    static let movingSpeed = 0.5
    // Even elite players rarely pass this, so faster jumps are tracking errors.
    static let maxSpeed = 7.0
    // A move away from base further than this counts as a footwork movement.
    static let moveDistance = 0.8
    // The player has recovered once back within this distance of base.
    static let recoveredDistance = 0.5
    // Taking longer than this to get back means the rally ended, not slow footwork.
    static let maxRecoveryS = 3.0
    // Knee bends deeper than this, with the feet far apart, count as a lunge.
    static let lungeKneeAngle = 120.0
    static let lungeStance = 0.45

    static func analyze(_ tracking: TrackingData, heightCm: Double) throws -> (FootworkStats, ChartData, [Tip]) {
        let times = tracking.times
        let width = tracking.width, height = tracking.height
        let heightM = heightCm / 100
        let n = times.count

        func pixel(_ frame: Int, _ index: Int) -> Point2 {
            let p = tracking.points[frame][index]
            return Point2(x: p.x * width, y: p.y * height)
        }
        func mean(_ frame: Int, _ indices: [Int]) -> Point2 {
            let pts = indices.map { pixel(frame, $0) }.filter { !$0.isMissing }
            if pts.isEmpty { return .missing }
            return Point2(x: pts.map(\.x).reduce(0, +) / Double(pts.count), y: pts.map(\.y).reduce(0, +) / Double(pts.count))
        }

        let feetPx = fillGaps((0..<n).map { mean($0, feet) }, times)
        let hipsPx = fillGaps((0..<n).map { mean($0, [leftHip, rightHip]) }, times)
        let nosePx = fillGaps((0..<n).map { pixel($0, nose) }, times)
        let tracked = feetPx.map { !$0.x.isNaN }
        if tracked.filter({ $0 }).count < 10 { throw AnalysisError.noPlayer }

        var bodyPx = [Double](repeating: .nan, count: n)
        for i in 0..<n {
            var fromNose = (feetPx[i] - nosePx[i]).length / noseHeightRatio
            if nosePx[i].y < 0.02 * height { fromNose = .nan }
            let fromHips = (feetPx[i] - hipsPx[i]).length / hipHeightRatio
            bodyPx[i] = fmax2(fromNose, fromHips)
        }
        bodyPx = rollingPercentile(bodyPx, times, windowS: 1.5, q: 90)

        let focalPx = (width / 2) / tan(cameraFOVDegrees * .pi / 180 / 2)
        var ground = [[Double]](repeating: [.nan, .nan], count: n)
        for i in 0..<n {
            let depth = focalPx * heightM / bodyPx[i]
            let side = (feetPx[i].x - width / 2) * depth / focalPx
            ground[i] = [side, depth]
        }
        ground = smooth(ground, times, windowS: 0.4)

        var step = [Double](), dt = [Double](), speedRaw = [Double]()
        for i in 1..<max(n, 1) {
            let s = hypot(ground[i][0] - ground[i - 1][0], ground[i][1] - ground[i - 1][1])
            let d = times[i] - times[i - 1]
            var v = d > 0 ? s / d : .nan
            var st = s
            if v > maxSpeed { v = .nan; st = .nan }
            step.append(st); dt.append(d); speedRaw.append(v)
        }
        let speed = smooth(speedRaw.map { [$0] }, Array(times.dropFirst())).map { $0[0] }
        let moving = speed.map { $0 > movingSpeed }

        var distanceM = 0.0, movingTime = 0.0
        for i in 0..<speed.count where moving[i] {
            if !step[i].isNaN { distanceM += step[i] }
            if !dt[i].isNaN { movingTime += dt[i] }
        }
        var duration = (times.last ?? 0) - (times.first ?? 0)
        if duration == 0 { duration = 1 }

        let base = [nanPercentile(ground.map { $0[0] }, 50), nanPercentile(ground.map { $0[1] }, 50)]
        let position = ground.map { [$0[0] - base[0], -($0[1] - base[1])] }

        let zones = zoneShares(position)
        let moves = findMoves(position, times)
        let lunges = findLunges(tracking.world, times)
        let stance = baseStance(tracking.world, position)

        let recoveries = moves.compactMap(\.recoveryS)
        let stats = FootworkStats(
            durationS: round1(duration),
            trackedPct: pyRound(Double(tracked.filter { $0 }.count) / Double(n) * 100),
            distanceM: round1(distanceM),
            avgSpeed: movingTime > 0 ? round2(distanceM / movingTime) : 0,
            topSpeed: moving.contains(true) ? round2(nanPercentile(speed, 97)) : 0,
            movingPct: pyRound(movingTime / duration * 100),
            zones: zones,
            moves: moves.count,
            recoveryS: meanRounded(recoveries),
            recoveryByDirection: recoveryByDirection(moves),
            lunges: lunges.count,
            lungeKneeAngle: meanRounded(lunges.map(\.kneeAngle)),
            stanceRatio: stance
        )
        let chart = ChartData(times: times, speed: [0] + speed, sideM: position.map { $0[0] }, depthM: position.map { $0[1] })
        return (stats, chart, feedback(stats))
    }

    static func feedback(_ stats: FootworkStats) -> [Tip] {
        var tips: [Tip] = []

        if let recovery = stats.recoveryS {
            if recovery > 1.5 {
                tips.append(Tip(kind: .work, text: "Recovery to base averages \(fmt(recovery)) s. Push back to the centre straight after each shot so you're ready earlier."))
            } else if recovery < 1.0 {
                tips.append(Tip(kind: .good, text: "Fast recovery: you get back to base in \(fmt(recovery)) s on average."))
            }
        }

        let byDirection = stats.recoveryByDirection
        if byDirection.count >= 2,
           let slowest = byDirection.max(by: { $0.value < $1.value }),
           let fastest = byDirection.min(by: { $0.value < $1.value }),
           slowest.value - fastest.value > 0.4 {
            tips.append(Tip(kind: .work, text: "Recovery is slowest after moves to the \(slowest.key) (\(fmt(slowest.value)) s vs \(fmt(fastest.value)) s to the \(fastest.key)). Drill that corner."))
        }

        if stats.lunges > 0, let angle = stats.lungeKneeAngle {
            let a = String(format: "%.0f", angle)
            if angle > 105 {
                tips.append(Tip(kind: .work, text: "Your lunges are shallow (knee at \(a)° on average). Bend the front knee closer to 90° to reach low shots."))
            } else if angle < 75 {
                tips.append(Tip(kind: .work, text: "Your lunges are very deep (knee at \(a)°). Keep the front knee above the ankle to protect it."))
            } else {
                tips.append(Tip(kind: .good, text: "Good lunge depth: your front knee bends to about \(a)°."))
            }
        }

        let zones = stats.zones
        let back = zones["back"] ?? 0, front = zones["front"] ?? 0
        let left = zones["left"] ?? 0, right = zones["right"] ?? 0
        if back > 50 {
            tips.append(Tip(kind: .work, text: "You spend \(back)% of the time near the back. Check your base isn't too deep, so you can reach the net in time."))
        }
        if front > 50 {
            tips.append(Tip(kind: .work, text: "You spend \(front)% of the time near the front. Your base may be too close to the net."))
        }
        if abs(left - right) > 30 {
            let heavy = left > right ? "left" : "right"
            tips.append(Tip(kind: .work, text: "Your movement leans to the \(heavy) side (\(max(left, right))% of the time). Practise moving evenly to both sides."))
        }

        if let stance = stats.stanceRatio {
            if stance < 1.0 {
                tips.append(Tip(kind: .work, text: "Your ready stance is narrow. Set your feet a little wider than your shoulders between shots for a faster first step."))
            } else {
                tips.append(Tip(kind: .good, text: "Solid ready stance: your feet are wider than your shoulders at base."))
            }
        }

        if stats.topSpeed >= 3 {
            tips.append(Tip(kind: .good, text: "Explosive movement: your top speed reached \(fmt(stats.topSpeed)) m/s."))
        }

        if stats.movingPct < 25 {
            tips.append(Tip(kind: .work, text: "You're moving only \(stats.movingPct)% of the time. Stay light on your feet with small steps between shots."))
        }

        if tips.isEmpty {
            tips.append(Tip(kind: .good, text: "Balanced footwork across the court. Keep it up!"))
        }
        return tips
    }

    // MARK: - Helpers

    static func fillGaps(_ points: [Point2], _ times: [Double]) -> [Point2] {
        var out = points
        let found = points.indices.filter { !points[$0].x.isNaN }
        if found.count < 2 { return out }
        for (a, b) in zip(found.dropLast(), found.dropFirst()) where b - a > 1 && times[b] - times[a] <= maxGapS {
            for k in (a + 1)..<b {
                let t = (times[k] - times[a]) / (times[b] - times[a])
                out[k] = Point2(x: points[a].x + t * (points[b].x - points[a].x), y: points[a].y + t * (points[b].y - points[a].y))
            }
        }
        return out
    }

    static func halfWindow(_ times: [Double], _ windowS: Double) -> Int {
        guard times.count > 1 else { return 1 }
        let dt = nanPercentile(zip(times.dropFirst(), times).map { $0 - $1 }, 50)
        return max(1, Int((windowS / dt / 2).rounded(.toNearestOrEven)))
    }

    /// Averages each row with its neighbours within the time window, skipping unknown values.
    static func smooth(_ values: [[Double]], _ times: [Double], windowS: Double = 0.3) -> [[Double]] {
        if times.count < 2 { return values }
        let half = halfWindow(times, windowS)
        let columns = values.first?.count ?? 0
        var out = values.map { _ in [Double](repeating: .nan, count: columns) }
        for i in values.indices where !values[i][0].isNaN {
            let lo = max(0, i - half), hi = min(values.count, i + half + 1)
            for c in 0..<columns {
                var sum = 0.0, count = 0.0
                for j in lo..<hi where !values[j][c].isNaN { sum += values[j][c]; count += 1 }
                out[i][c] = count > 0 ? sum / count : .nan
            }
        }
        return out
    }

    static func rollingPercentile(_ values: [Double], _ times: [Double], windowS: Double, q: Double) -> [Double] {
        let half = times.count > 1 ? halfWindow(times, windowS) : 1
        let overall = nanPercentile(values, q)
        return values.indices.map { i in
            let window = Array(values[max(0, i - half)..<min(values.count, i + half + 1)])
            let p = nanPercentile(window, q)
            return p.isNaN ? overall : p
        }
    }

    static func zoneShares(_ position: [[Double]]) -> [String: Int] {
        let pos = position.filter { !$0[0].isNaN }
        guard !pos.isEmpty else { return ["front": 0, "middle": 0, "back": 0, "left": 0, "right": 0] }
        let xs = pos.map { $0[0] }, ys = pos.map { $0[1] }
        let lo = nanPercentile(ys, 2), hi = nanPercentile(ys, 98)
        var third = (hi - lo) / 3
        if third == 0 { third = 1 }
        let mid = (nanPercentile(xs, 2) + nanPercentile(xs, 98)) / 2
        let count = Double(pos.count)
        let front = ys.filter { $0 < lo + third }.count
        let back = ys.filter { $0 > hi - third }.count
        let left = xs.filter { $0 < mid }.count
        return [
            "front": pyRound(Double(front) / count * 100),
            "middle": pyRound(Double(pos.count - front - back) / count * 100),
            "back": pyRound(Double(back) / count * 100),
            "left": pyRound(Double(left) / count * 100),
            "right": pyRound(Double(pos.count - left) / count * 100),
        ]
    }

    struct Move { var peakTime: Double; var direction: String; var recoveryS: Double? }

    static func findMoves(_ position: [[Double]], _ times: [Double]) -> [Move] {
        let distance = position.map { hypot($0[0], $0[1]) }
        var moves: [Move] = []
        var i = 0
        let n = distance.count
        while i < n {
            if !(distance[i] > moveDistance) { i += 1; continue }
            let start = i
            while i < n && !(distance[i] < recoveredDistance) { i += 1 }
            var peak = start
            for k in start..<i where !distance[k].isNaN && (distance[peak].isNaN || distance[k] > distance[peak]) { peak = k }
            var recovery: Double? = i < n ? times[i] - times[peak] : nil
            if let r = recovery, r > maxRecoveryS { recovery = nil }
            let x = position[peak][0], y = position[peak][1]
            let direction = abs(y) > abs(x) ? (y < 0 ? "front" : "back") : (x < 0 ? "left" : "right")
            moves.append(Move(peakTime: times[peak], direction: direction, recoveryS: recovery))
        }
        return moves
    }

    static func recoveryByDirection(_ moves: [Move]) -> [String: Double] {
        var grouped: [String: [Double]] = [:]
        for move in moves { if let r = move.recoveryS { grouped[move.direction, default: []].append(r) } }
        return grouped.filter { $0.value.count >= 2 }.compactMapValues { meanRounded($0) }
    }

    static func kneeAngle(_ frame: [Point3], _ hip: Int, _ knee: Int, _ ankle: Int) -> Double {
        let a = frame[hip] - frame[knee], b = frame[ankle] - frame[knee]
        let cos = a.dot(b) / (a.length * b.length)
        if cos.isNaN { return .nan }
        return acos(min(1, max(-1, cos))) * 180 / .pi
    }

    struct Lunge { var time: Double; var kneeAngle: Double }

    static func findLunges(_ world: [[Point3]], _ times: [Double]) -> [Lunge] {
        let knee = world.map { fmin2(kneeAngle($0, leftHip, leftKnee, leftAnkle), kneeAngle($0, rightHip, rightKnee, rightAnkle)) }
        let leg = nanPercentile(world.map { ($0[leftHip] - $0[leftAnkle]).length }, 50)
        let inLunge = world.indices.map { i -> Bool in
            let stance = (world[i][leftAnkle] - world[i][rightAnkle]).length / (leg / 0.53)
            return knee[i] < lungeKneeAngle && stance > lungeStance
        }
        var lunges: [Lunge] = []
        var i = 0
        while i < inLunge.count {
            if !inLunge[i] { i += 1; continue }
            let start = i
            while i < inLunge.count && inLunge[i] { i += 1 }
            if times[i - 1] - times[start] >= 0.1 || i - start >= 2 {
                let deepest = knee[start..<i].filter { !$0.isNaN }.min() ?? .nan
                lunges.append(Lunge(time: times[start], kneeAngle: deepest))
            }
        }
        return lunges
    }

    static func baseStance(_ world: [[Point3]], _ position: [[Double]]) -> Double? {
        let atBase = position.indices.filter { hypot(position[$0][0], position[$0][1]) < recoveredDistance }
        if atBase.count < 5 { return nil }
        let ratios = atBase.map { i -> Double in
            let feet = (world[i][leftAnkle] - world[i][rightAnkle]).length
            let shoulders = (world[i][leftShoulder] - world[i][rightShoulder]).length
            return feet / shoulders
        }
        let ratio = nanPercentile(ratios, 50)
        return ratio.isNaN ? nil : round2(ratio)
    }
}

// MARK: - Number helpers shared by the app

/// Percentile of the known values (like numpy's nanpercentile with linear interpolation). NaN if none are known.
func nanPercentile(_ values: [Double], _ q: Double) -> Double {
    let known = values.filter { !$0.isNaN }.sorted()
    if known.isEmpty { return .nan }
    let pos = q / 100 * Double(known.count - 1)
    let lo = Int(pos.rounded(.down)), hi = min(lo + 1, known.count - 1)
    return known[lo] + (pos - Double(lo)) * (known[hi] - known[lo])
}

/// Like numpy fmax / fmin: ignores a NaN side.
func fmax2(_ a: Double, _ b: Double) -> Double { a.isNaN ? b : (b.isNaN ? a : max(a, b)) }
func fmin2(_ a: Double, _ b: Double) -> Double { a.isNaN ? b : (b.isNaN ? a : min(a, b)) }

func pyRound(_ x: Double) -> Int { x.isNaN ? 0 : Int(x.rounded(.toNearestOrEven)) }
func round1(_ x: Double) -> Double { (x * 10).rounded(.toNearestOrEven) / 10 }
func round2(_ x: Double) -> Double { (x * 100).rounded(.toNearestOrEven) / 100 }

func meanRounded(_ values: [Double]) -> Double? {
    let known = values.filter { !$0.isNaN }
    if known.isEmpty { return nil }
    return round2(known.reduce(0, +) / Double(known.count))
}

/// Writes a number the way Python prints it: 1.0, 1.03, 3.51.
func fmt(_ x: Double) -> String { "\(x)" }
