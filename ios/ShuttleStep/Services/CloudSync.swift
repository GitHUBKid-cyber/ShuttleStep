// Saves match stats to Firebase Firestore under users/<user id>/analyses/<analysis id>.
// Only stats, tips and chart data go online. Videos stay on the phone.

import FirebaseFirestore
import Foundation

struct CloudSync {
    private var db: Firestore { Firestore.firestore() }

    private func collection(_ owner: String) -> CollectionReference {
        db.collection("users").document(owner).collection("analyses")
    }

    func save(_ record: AnalysisRecord, owner: String) async throws {
        var copy = record
        copy.videoFile = nil  // the video file only exists on this phone
        try collection(owner).document(record.id).setData(from: copy)
    }

    func fetchAll(owner: String) async throws -> [AnalysisRecord] {
        let snapshot = try await collection(owner).getDocuments()
        return snapshot.documents.compactMap { try? $0.data(as: AnalysisRecord.self) }
    }

    func delete(id: String, owner: String) async throws {
        try await collection(owner).document(id).delete()
    }

    /// Deletes every saved match of this account (used when the user deletes their account).
    func deleteEverything(owner: String) async throws {
        let snapshot = try await collection(owner).getDocuments()
        for document in snapshot.documents {
            try await document.reference.delete()
        }
        try await db.collection("users").document(owner).delete()
    }
}
