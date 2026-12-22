// Body tracking: runs MediaPipe Pose on the phone, frame by frame, over a video from the camera roll.

import AVFoundation
import MediaPipeTasksVision
import UIKit

enum TrackingError: LocalizedError {
    case noVideoTrack
    case unreadable
    case modelMissing

    var errorDescription: String? {
        switch self {
        case .noVideoTrack: return "This file has no video in it."
        case .unreadable: return "Could not open this video. Try another clip from your camera roll."
        case .modelMissing: return "The body-tracking model is missing from the app."
        }
    }
}

struct PoseTracker {
    /// We look at 15 frames per second, like the website. That's plenty for footwork and keeps it quick.
    static let targetFPS = 15.0

    /// Finds the player's 33 body points in each sampled frame.
    /// `progress` is called with values from 0 to 1 as the video is read.
    static func track(url: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> TrackingData {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw TrackingError.noVideoTrack }
        let (naturalSize, transform) = try await track.load(.naturalSize, .preferredTransform)
        let duration = try await asset.load(.duration).seconds

        // Phone videos are often stored sideways with a note saying how to turn them upright.
        let upright = CGRect(origin: .zero, size: naturalSize).applying(transform)
        let width = abs(upright.width), height = abs(upright.height)
        let orientation = imageOrientation(transform)

        guard let modelPath = Bundle.main.path(forResource: "pose_landmarker_full", ofType: "task") else {
            throw TrackingError.modelMissing
        }
        let options = PoseLandmarkerOptions()
        options.baseOptions.modelAssetPath = modelPath
        options.runningMode = .video
        options.numPoses = 1
        let landmarker = try PoseLandmarker(options: options)

        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        ])
        output.alwaysCopiesSampleData = false
        reader.add(output)
        guard reader.startReading() else { throw TrackingError.unreadable }

        var points: [[Point2]] = [], visibility: [[Double]] = [], world: [[Point3]] = [], times: [Double] = []
        var nextTime = 0.0
        var lastTimestamp = -1

        while let sample = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            let seconds = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            guard seconds.isFinite, seconds + 0.001 >= nextTime, let pixels = CMSampleBufferGetImageBuffer(sample) else { continue }
            nextTime = seconds + 1 / targetFPS

            let timestamp = max(lastTimestamp + 1, Int(seconds * 1000))
            lastTimestamp = timestamp
            let result = try autoreleasepool {
                try landmarker.detect(videoFrame: try MPImage(pixelBuffer: pixels, orientation: orientation),
                                      timestampInMilliseconds: timestamp)
            }

            if let pose = result.landmarks.first, let poseWorld = result.worldLandmarks.first {
                points.append(pose.map { Point2(x: Double($0.x), y: Double($0.y)) })
                visibility.append(pose.map { $0.visibility?.doubleValue ?? 1 })
                world.append(poseWorld.map { Point3(x: Double($0.x), y: Double($0.y), z: Double($0.z)) })
            } else {
                points.append(Array(repeating: .missing, count: 33))
                visibility.append(Array(repeating: 0, count: 33))
                world.append(Array(repeating: .missing, count: 33))
            }
            times.append(seconds)
            if duration > 0 { progress(min(1, seconds / duration)) }
        }

        if reader.status == .failed { throw reader.error ?? TrackingError.unreadable }
        if times.isEmpty { throw TrackingError.unreadable }
        return TrackingData(points: points, visibility: visibility, world: world, times: times, width: width, height: height)
    }

    /// Which way to turn the stored picture so the player stands upright.
    static func imageOrientation(_ t: CGAffineTransform) -> UIImage.Orientation {
        switch (t.a.rounded(), t.b.rounded(), t.c.rounded(), t.d.rounded()) {
        case (0, 1, -1, 0): return .right
        case (0, -1, 1, 0): return .left
        case (-1, 0, 0, -1): return .down
        default: return .up
        }
    }

    /// The upright size of a video, for lining the skeleton up with the replay.
    static func uprightSize(of url: URL) async -> CGSize? {
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .video).first,
              let (size, transform) = try? await track.load(.naturalSize, .preferredTransform) else { return nil }
        let rect = CGRect(origin: .zero, size: size).applying(transform)
        return CGSize(width: abs(rect.width), height: abs(rect.height))
    }
}
