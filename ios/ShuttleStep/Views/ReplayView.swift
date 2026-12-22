// Plays the match video with the tracked skeleton drawn on top.

import AVKit
import SwiftUI

struct ReplayView: View {
    let url: URL
    let replay: ReplayData
    let videoSize: CGSize

    @State private var player: AVPlayer?
    @State private var currentTime: Double = 0
    @State private var observer: Any?

    /// Which body points are joined by bones (MediaPipe's pose connections).
    static let connections: [(Int, Int)] = [
        (0, 1), (1, 2), (2, 3), (3, 7), (0, 4), (4, 5), (5, 6), (6, 8), (9, 10),
        (11, 12), (11, 13), (13, 15), (15, 17), (15, 19), (15, 21), (17, 19),
        (12, 14), (14, 16), (16, 18), (16, 20), (16, 22), (18, 20),
        (11, 23), (12, 24), (23, 24), (23, 25), (24, 26), (25, 27), (26, 28),
        (27, 29), (28, 30), (29, 31), (30, 32), (27, 31), (28, 32),
    ]

    var body: some View {
        ZStack {
            if let player {
                VideoPlayer(player: player) {
                    skeleton.allowsHitTesting(false)
                }
            } else {
                Color.black
            }
        }
        .aspectRatio(videoSize.width / max(videoSize.height, 1), contentMode: .fit)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .onAppear(perform: setUp)
        .onDisappear(perform: tearDown)
    }

    private var skeleton: some View {
        Canvas { context, size in
            guard let frame = replay.frame(at: currentTime) else { return }
            // The video fills the box exactly, because the box has the video's shape.
            func point(_ i: Int) -> CGPoint { CGPoint(x: CGFloat(frame[i * 3]) * size.width, y: CGFloat(frame[i * 3 + 1]) * size.height) }
            func visible(_ i: Int) -> Bool { frame[i * 3 + 2] > 0.5 }

            var bones = Path()
            for (a, b) in Self.connections where visible(a) && visible(b) {
                bones.move(to: point(a))
                bones.addLine(to: point(b))
            }
            context.stroke(bones, with: .color(Theme.lightGreen), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            for i in 0..<33 where visible(i) {
                let p = point(i)
                context.fill(Path(ellipseIn: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)), with: .color(.white))
            }
        }
    }

    private func setUp() {
        let player = AVPlayer(url: url)
        player.isMuted = true
        observer = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { time in
            currentTime = time.seconds
        }
        self.player = player
    }

    private func tearDown() {
        if let observer { player?.removeTimeObserver(observer) }
        player?.pause()
        observer = nil
        player = nil
    }
}
