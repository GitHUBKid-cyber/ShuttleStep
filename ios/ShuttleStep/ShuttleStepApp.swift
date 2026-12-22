// The app's starting point.

import FirebaseCore
import GoogleSignIn
import SwiftUI

@main
struct ShuttleStepApp: App {
    @StateObject private var auth: AuthManager
    @StateObject private var store = AnalysisStore()

    init() {
        // Firebase only starts once GoogleService-Info.plist has been added (see ios/SETUP.md).
        // Until then the app still works, with everything saved on the phone only.
        if Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil {
            FirebaseApp.configure()
        }
        _auth = StateObject(wrappedValue: AuthManager())
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(auth)
                .environmentObject(store)
                .tint(Theme.green)
                .onOpenURL { GIDSignIn.sharedInstance.handle($0) }
                .task(id: auth.userID) {
                    await store.switchOwner(to: auth.userID, cloud: auth.isSignedIn ? CloudSync() : nil)
                }
        }
    }
}

struct RootView: View {
    var body: some View {
        TabView {
            NavigationStack { AnalyzeView() }
                .tabItem { Label("Analyze", systemImage: "figure.badminton") }
            NavigationStack { MyVideosView() }
                .tabItem { Label("My videos", systemImage: "film.stack") }
            NavigationStack { AccountView() }
                .tabItem { Label("Account", systemImage: "person.crop.circle") }
        }
    }
}
