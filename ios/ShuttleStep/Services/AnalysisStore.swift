// Keeps every analysis on the phone, and copies the stats to the signed-in user's account so they come back on a new phone.

import Foundation
import SwiftUI

@MainActor
final class AnalysisStore: ObservableObject {
    /// Everything saved on this phone, newest first, for every account that has used it.
    @Published private(set) var all: [AnalysisRecord] = []
    /// Shown on the My videos screen when an online save or download fails.
    @Published var syncError: String?

    private let fileManager = FileManager.default
    private var cloud: CloudSync?
    private(set) var currentOwner: String?

    static let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    static let analysesFolder = documents.appendingPathComponent("Analyses", isDirectory: true)
    static let videosFolder = documents.appendingPathComponent("Videos", isDirectory: true)

    init() {
        try? fileManager.createDirectory(at: Self.analysesFolder, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: Self.videosFolder, withIntermediateDirectories: true)
        loadFromDisk()
    }

    /// The analyses that belong to whoever is using the app right now.
    var mine: [AnalysisRecord] { all.filter { $0.owner == currentOwner } }

    // MARK: Signing in and out

    /// Called when someone signs in or out. Guest analyses move into the account, like on the website.
    func switchOwner(to owner: String?, cloud: CloudSync?) async {
        currentOwner = owner
        self.cloud = cloud
        guard let owner, let cloud else { return }

        for var record in all where record.owner == nil {
            record.owner = owner
            writeToDisk(record)
            await upload(record)
        }
        do {
            let online = try await cloud.fetchAll(owner: owner)
            for var record in online {
                record.owner = owner
                if let local = all.first(where: { $0.id == record.id }) {
                    record.videoFile = local.videoFile
                }
                writeToDisk(record)
            }
            syncError = nil
        } catch {
            syncError = "Couldn't load your saved matches: \(error.localizedDescription)"
        }
        loadFromDisk()
    }

    // MARK: Saving and deleting

    func save(_ record: AnalysisRecord, replay: ReplayData) async {
        var record = record
        record.owner = currentOwner
        writeToDisk(record)
        if let data = try? JSONEncoder().encode(replay) {
            try? data.write(to: replayURL(record.id))
        }
        loadFromDisk()
        await upload(record)
    }

    func delete(_ record: AnalysisRecord) async {
        removeLocal(record)
        loadFromDisk()
        if let owner = record.owner, let cloud {
            do { try await cloud.delete(id: record.id, owner: owner) } catch {
                syncError = "Deleted on this phone, but not online yet: \(error.localizedDescription)"
            }
        }
    }

    /// Removes every analysis and video of one account from this phone (used when deleting the account).
    func removeAllLocal(owner: String) {
        for record in all where record.owner == owner { removeLocal(record) }
        loadFromDisk()
    }

    // MARK: Files

    func videoURL(for record: AnalysisRecord) -> URL? {
        guard let name = record.videoFile else { return nil }
        let url = Self.videosFolder.appendingPathComponent(name)
        return fileManager.fileExists(atPath: url.path) ? url : nil
    }

    func replay(for record: AnalysisRecord) -> ReplayData? {
        guard let data = try? Data(contentsOf: replayURL(record.id)) else { return nil }
        return try? JSONDecoder().decode(ReplayData.self, from: data)
    }

    private func upload(_ record: AnalysisRecord) async {
        guard let owner = record.owner, let cloud else { return }
        do {
            try await cloud.save(record, owner: owner)
            syncError = nil
        } catch {
            syncError = "Saved on this phone, but couldn't save to your account: \(error.localizedDescription)"
        }
    }

    private func recordURL(_ id: String) -> URL { Self.analysesFolder.appendingPathComponent("\(id).json") }
    private func replayURL(_ id: String) -> URL { Self.analysesFolder.appendingPathComponent("\(id).replay.json") }

    private func writeToDisk(_ record: AnalysisRecord) {
        if let data = try? JSONEncoder().encode(record) {
            try? data.write(to: recordURL(record.id), options: .atomic)
        }
    }

    private func removeLocal(_ record: AnalysisRecord) {
        try? fileManager.removeItem(at: recordURL(record.id))
        try? fileManager.removeItem(at: replayURL(record.id))
        if let url = videoURL(for: record) { try? fileManager.removeItem(at: url) }
    }

    private func loadFromDisk() {
        let files = (try? fileManager.contentsOfDirectory(at: Self.analysesFolder, includingPropertiesForKeys: nil)) ?? []
        all = files
            .filter { $0.pathExtension == "json" && !$0.lastPathComponent.hasSuffix(".replay.json") }
            .compactMap { try? JSONDecoder().decode(AnalysisRecord.self, from: Data(contentsOf: $0)) }
            .sorted { $0.createdAt > $1.createdAt }
    }
}
