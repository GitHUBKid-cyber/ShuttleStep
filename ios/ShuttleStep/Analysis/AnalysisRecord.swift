// One analyzed video: the stats, tips and chart data that get saved, on the phone and in the user's account.

import Foundation

struct AnalysisRecord: Codable, Identifiable, Equatable {
    var id: String
    /// Firebase user id of the owner, or nil for a guest (not signed in).
    var owner: String?
    var createdAt: Date
    var videoName: String
    var heightCm: Double
    var stats: FootworkStats
    var tips: [Tip]
    /// A trimmed copy of the speed and position data (at most 600 points), small enough to save online.
    var chart: ChartData
    /// The video's file name inside the app's own folder on this phone. Videos are never uploaded.
    var videoFile: String?
    /// Width and height of the upright video, used to line the skeleton up with the replay.
    var videoWidth: Double
    var videoHeight: Double
}

/// The skeleton for the replay: 33 points per sampled frame. Kept only on the phone because it is large.
struct ReplayData: Codable {
    var times: [Double]
    /// For each frame, 33 × (x, y, visibility), with x and y from 0 to 1. Empty when no player was found.
    var frames: [[Float]]

    init(tracking: TrackingData) {
        times = tracking.times
        frames = tracking.points.indices.map { i in
            let points = tracking.points[i]
            if points.first?.isMissing ?? true { return [] }
            var out: [Float] = []
            out.reserveCapacity(99)
            for (p, v) in zip(points, tracking.visibility[i]) {
                out += [Float(p.x), Float(p.y), Float(v.isNaN ? 0 : v)]
            }
            return out
        }
    }

    /// The frame closest to a moment in the video.
    func frame(at seconds: Double) -> [Float]? {
        guard !times.isEmpty else { return nil }
        var lo = 0, hi = times.count - 1
        while lo < hi {
            let mid = (lo + hi) / 2
            if times[mid] < seconds { lo = mid + 1 } else { hi = mid }
        }
        if lo > 0, abs(times[lo - 1] - seconds) < abs(times[lo] - seconds) { lo -= 1 }
        return frames[lo].isEmpty ? nil : frames[lo]
    }
}
