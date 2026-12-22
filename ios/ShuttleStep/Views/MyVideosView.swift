// The list of past analyses, newest first.

import SwiftUI

struct MyVideosView: View {
    @EnvironmentObject private var store: AnalysisStore
    @EnvironmentObject private var auth: AuthManager

    var body: some View {
        List {
            if !auth.isSignedIn {
                Section {
                    Text(auth.isConfigured
                         ? "You're using ShuttleStep as a guest, so matches are saved on this phone only. Sign in on the Account tab to keep them in your account."
                         : "Matches are saved on this phone.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            if let error = store.syncError {
                Section { Text(error).font(.footnote).foregroundStyle(.orange) }
            }
            if store.mine.isEmpty {
                ContentUnavailableView("No videos yet", systemImage: "figure.badminton",
                                       description: Text("Analyze a video and it will show up here."))
            }
            ForEach(store.mine) { record in
                NavigationLink {
                    ResultsView(record: record)
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(record.videoName).font(.headline)
                        Text(record.createdAt.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption).foregroundStyle(.secondary)
                        HStack(spacing: 12) {
                            Label("\(fmt(record.stats.distanceM)) m", systemImage: "figure.run")
                            Label("\(fmt(record.stats.topSpeed)) m/s", systemImage: "speedometer")
                            Label("\(record.stats.lunges) lunges", systemImage: "arrow.down.right")
                        }
                        .font(.caption)
                        .foregroundStyle(Theme.green)
                    }
                    .padding(.vertical, 2)
                }
            }
            .onDelete { offsets in
                let records = offsets.map { store.mine[$0] }
                Task { for record in records { await store.delete(record) } }
            }
        }
        .navigationTitle("My videos")
    }
}
