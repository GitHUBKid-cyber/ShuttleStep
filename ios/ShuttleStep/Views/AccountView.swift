// Sign in with Google or Apple, sign out, and delete the account.

import AuthenticationServices
import GoogleSignInSwift
import SwiftUI

struct AccountView: View {
    @EnvironmentObject private var auth: AuthManager
    @EnvironmentObject private var store: AnalysisStore
    @Environment(\.colorScheme) private var colorScheme
    @State private var confirmDelete = false
    @State private var working = false

    var body: some View {
        Form {
            if !auth.isConfigured {
                Section {
                    Text("Sign-in isn't set up yet. Add the GoogleService-Info.plist file from Firebase to turn it on (see ios/SETUP.md). Until then, everything is saved on this phone.")
                        .font(.footnote)
                }
            } else if auth.isSignedIn {
                Section("Signed in") {
                    if let name = auth.displayName, !name.isEmpty { LabeledContent("Name", value: name) }
                    if let email = auth.email { LabeledContent("Email", value: email) }
                    Text("Your match stats are saved to your account and come back when you sign in on another iPhone. Videos stay on the phone they were analyzed on.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section {
                    Button("Sign out") { auth.signOut() }
                    Button("Delete my account", role: .destructive) { confirmDelete = true }
                        .disabled(working)
                } footer: {
                    Text("Deleting your account removes your saved matches and their videos from this phone and from our servers.")
                }
            } else {
                Section {
                    Text("Sign in to keep your match stats in your account, so you never lose them.")
                        .font(.subheadline)
                    GoogleSignInButton(scheme: colorScheme == .dark ? .dark : .light, style: .wide) {
                        Task { await auth.signInWithGoogle() }
                    }
                    .frame(height: 48)
                    SignInWithAppleButton(.signIn) { request in
                        auth.prepareAppleRequest(request)
                    } onCompletion: { result in
                        Task { await auth.finishAppleSignIn(result) }
                    }
                    .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                    .frame(height: 48)
                } footer: {
                    Text("You can also use ShuttleStep without signing in. Your matches are then saved on this phone only.")
                }
            }

            if let error = auth.errorMessage {
                Section { Text(error).font(.footnote).foregroundStyle(.red) }
            }

            Section("About") {
                Text("ShuttleStep analyzes badminton footwork with on-device body tracking (MediaPipe). Your videos never leave your phone.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Account")
        .confirmationDialog("Delete your account?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete account and all matches", role: .destructive) {
                working = true
                Task {
                    _ = await auth.deleteAccount(store: store)
                    working = false
                }
            }
        } message: {
            Text("You'll be asked to sign in once more to confirm. This can't be undone.")
        }
    }
}
