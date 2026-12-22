// The first screen: pick a video, enter the player's height, and analyze it on the phone.

import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

enum Theme {
    static let green = Color(red: 0x1f / 255, green: 0x9d / 255, blue: 0x55 / 255)
    static let lightGreen = Color(red: 0x6f / 255, green: 0xe3 / 255, blue: 0x9b / 255)
    static let dark = Color(red: 0x1c / 255, green: 0x1b / 255, blue: 0x1b / 255)
    static let workBackground = Color.orange.opacity(0.12)
    static let goodBackground = green.opacity(0.12)
}

/// A video picked from the camera roll, copied into the app's own folder.
struct PickedVideo: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { video in
            SentTransferredFile(video.url)
        } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let destination = AnalysisStore.videosFolder.appendingPathComponent("\(UUID().uuidString).\(ext)")
            try FileManager.default.copyItem(at: received.file, to: destination)
            return PickedVideo(url: destination)
        }
    }
}

struct AnalyzeView: View {
    @EnvironmentObject private var store: AnalysisStore
    @AppStorage("heightCm") private var heightCm: Double = 170

    @State private var pickerItem: PhotosPickerItem?
    @State private var video: PickedVideo?
    @State private var videoName = ""
    @State private var loadingVideo = false
    @State private var progress: Double?
    @State private var errorMessage: String?
    @State private var finished: AnalysisRecord?
    @State private var job: Task<Void, Never>?

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    Image("Logo")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 56, height: 56)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Analyze your footwork").font(.title2.bold())
                        Text("Pick a singles clip filmed from behind the court. ShuttleStep tracks your movement right on your phone.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }

            Section("Match video") {
                PhotosPicker(selection: $pickerItem, matching: .videos, photoLibrary: .shared()) {
                    HStack {
                        Label(video == nil ? "Choose a video" : "Choose a different video", systemImage: "video.badge.plus")
                        Spacer()
                        if loadingVideo { ProgressView() }
                    }
                }
                if video != nil {
                    Label("Video ready", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.green)
                }
            }

            Section {
                Stepper(value: $heightCm, in: 100...230, step: 1) {
                    HStack {
                        Text("Player's height")
                        Spacer()
                        Text("\(Int(heightCm)) cm").monospacedDigit().foregroundStyle(.secondary)
                    }
                }
            } footer: {
                Text("We use the player's height as a ruler to measure distances in metres.")
            }

            if let errorMessage {
                Section { Text(errorMessage).foregroundStyle(.red) }
            }

            Section {
                if let progress {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Analyzing… \(Int(progress * 100))%").font(.headline)
                        ProgressView(value: progress)
                        Text("Keep ShuttleStep open until this finishes. A 2-minute clip takes about a minute.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Button("Cancel", role: .destructive) { job?.cancel() }
                    }
                    .padding(.vertical, 4)
                } else {
                    Button {
                        startAnalysis()
                    } label: {
                        Text("Analyze video").frame(maxWidth: .infinity).bold()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(video == nil || loadingVideo)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            }

            Section("For the best results") {
                tip(1, "Keep the phone still, behind the back line, at head height or higher.")
                tip(2, "Make sure the player's whole body, feet included, stays in the frame.")
                tip(3, "Film in landscape with good light, and keep other people out of that half of the court.")
                tip(4, "Clips of 30 seconds to 2 minutes work best.")
            }
        }
        .navigationTitle("ShuttleStep")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $finished) { record in
            ResultsView(record: record)
        }
        .onChange(of: pickerItem) { _, item in
            Task { await load(item) }
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    private func tip(_ number: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(number)").bold().foregroundStyle(Theme.green)
            Text(text).font(.subheadline)
        }
    }

    private func load(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        loadingVideo = true
        errorMessage = nil
        defer { loadingVideo = false }
        do {
            if let old = video { try? FileManager.default.removeItem(at: old.url) }
            video = try await item.loadTransferable(type: PickedVideo.self)
            videoName = "Video from \(Date.now.formatted(date: .abbreviated, time: .shortened))"
            if video == nil { errorMessage = "Couldn't open that video. Try another one." }
        } catch {
            video = nil
            errorMessage = "Couldn't open that video: \(error.localizedDescription)"
        }
    }

    private func startAnalysis() {
        guard let video else { return }
        errorMessage = nil
        progress = 0
        UIApplication.shared.isIdleTimerDisabled = true  // keep the screen on while analyzing
        let height = heightCm
        let name = videoName
        job = Task {
            defer {
                progress = nil
                UIApplication.shared.isIdleTimerDisabled = false
            }
            do {
                // PoseTracker runs in the background, so the screen stays smooth while it works.
                let tracking = try await PoseTracker.track(url: video.url) { value in
                    Task { @MainActor in progress = value }
                }
                let (stats, chart, tips) = try FootworkAnalysis.analyze(tracking, heightCm: height)
                let record = AnalysisRecord(
                    id: String(UUID().uuidString.prefix(12)).lowercased(),
                    owner: nil,
                    createdAt: .now,
                    videoName: name,
                    heightCm: height,
                    stats: stats,
                    tips: tips,
                    chart: chart.shrunk(),
                    videoFile: video.url.lastPathComponent,
                    videoWidth: tracking.width,
                    videoHeight: tracking.height
                )
                await store.save(record, replay: ReplayData(tracking: tracking))
                self.video = nil
                pickerItem = nil
                finished = store.all.first { $0.id == record.id } ?? record
            } catch is CancellationError {
                errorMessage = "Analysis cancelled."
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

extension AnalysisRecord: Hashable {
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}
