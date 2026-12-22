// Sign in with Google or Apple through Firebase Authentication, sign out, and delete the account.
// Apple requires the Apple option whenever Google sign-in is offered, and requires a way to delete the account.

import AuthenticationServices
import CryptoKit
import FirebaseAuth
import FirebaseCore
import GoogleSignIn
import SwiftUI

@MainActor
final class AuthManager: ObservableObject {
    /// False until the GoogleService-Info.plist file from Firebase is added to the app (see the setup guide).
    let isConfigured: Bool
    @Published private(set) var userID: String?
    @Published private(set) var displayName: String?
    @Published private(set) var email: String?
    @Published var errorMessage: String?

    private var listener: AuthStateDidChangeListenerHandle?
    private var currentNonce: String?

    init() {
        isConfigured = FirebaseApp.app() != nil
        guard isConfigured else { return }
        listener = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            Task { @MainActor in self?.update(user) }
        }
    }

    var isSignedIn: Bool { userID != nil }

    private func update(_ user: User?) {
        userID = user?.uid
        displayName = user?.displayName
        email = user?.email
    }

    // MARK: Google

    func signInWithGoogle() async {
        guard let clientID = FirebaseApp.app()?.options.clientID, let presenter = Self.topViewController() else { return }
        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: clientID)
        do {
            let result = try await GIDSignIn.sharedInstance.signIn(withPresenting: presenter)
            guard let idToken = result.user.idToken?.tokenString else { return }
            let credential = GoogleAuthProvider.credential(withIDToken: idToken, accessToken: result.user.accessToken.tokenString)
            try await Auth.auth().signIn(with: credential)
            errorMessage = nil
        } catch let error as GIDSignInError where error.code == .canceled {
            // The user closed the Google window. Nothing to do.
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    // MARK: Apple

    /// Fills in the Apple sign-in request. Used by SignInWithAppleButton.
    func prepareAppleRequest(_ request: ASAuthorizationAppleIDRequest) {
        let nonce = Self.randomNonce()
        currentNonce = nonce
        request.requestedScopes = [.fullName, .email]
        request.nonce = Self.sha256(nonce)
    }

    func finishAppleSignIn(_ result: Result<ASAuthorization, Error>) async {
        switch result {
        case .failure(let error):
            if (error as? ASAuthorizationError)?.code != .canceled { errorMessage = error.localizedDescription }
        case .success(let authorization):
            guard let apple = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let nonce = currentNonce,
                  let tokenData = apple.identityToken,
                  let token = String(data: tokenData, encoding: .utf8) else {
                errorMessage = "Apple sign-in didn't return a login token. Please try again."
                return
            }
            let credential = OAuthProvider.appleCredential(withIDToken: token, rawNonce: nonce, fullName: apple.fullName)
            do {
                try await Auth.auth().signIn(with: credential)
                errorMessage = nil
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    // MARK: Sign out and delete

    func signOut() {
        GIDSignIn.sharedInstance.signOut()
        do { try Auth.auth().signOut() } catch { errorMessage = error.localizedDescription }
    }

    /// Deletes the user's saved matches, their videos on this phone, and the account itself.
    func deleteAccount(store: AnalysisStore) async -> Bool {
        guard let user = Auth.auth().currentUser else { return false }
        let uid = user.uid
        do {
            // Apple and Firebase need a fresh sign-in before an account can be deleted.
            try await reauthenticate(user)
            try await CloudSync().deleteEverything(owner: uid)
            try await user.delete()
            GIDSignIn.sharedInstance.signOut()
            store.removeAllLocal(owner: uid)
            errorMessage = nil
            return true
        } catch {
            errorMessage = "Couldn't delete your account: \(error.localizedDescription)"
            return false
        }
    }

    private func reauthenticate(_ user: User) async throws {
        let providers = user.providerData.map(\.providerID)
        if providers.contains("apple.com") {
            let nonce = Self.randomNonce()
            let request = ASAuthorizationAppleIDProvider().createRequest()
            request.nonce = Self.sha256(nonce)
            let apple = try await AppleSignInRunner().run(request)
            guard let tokenData = apple.identityToken, let token = String(data: tokenData, encoding: .utf8) else { return }
            let credential = OAuthProvider.appleCredential(withIDToken: token, rawNonce: nonce, fullName: apple.fullName)
            try await user.reauthenticate(with: credential)
            // Apple asks apps to cancel their Sign in with Apple access when an account is deleted.
            if let codeData = apple.authorizationCode, let code = String(data: codeData, encoding: .utf8) {
                try await Auth.auth().revokeToken(withAuthorizationCode: code)
            }
        } else if providers.contains("google.com"),
                  let clientID = FirebaseApp.app()?.options.clientID,
                  let presenter = Self.topViewController() {
            GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: clientID)
            let result = try await GIDSignIn.sharedInstance.signIn(withPresenting: presenter)
            guard let idToken = result.user.idToken?.tokenString else { return }
            let credential = GoogleAuthProvider.credential(withIDToken: idToken, accessToken: result.user.accessToken.tokenString)
            try await user.reauthenticate(with: credential)
        }
    }

    // MARK: Helpers

    static func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var top = scene?.windows.first(where: \.isKeyWindow)?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }

    static func randomNonce(length: Int = 32) -> String {
        let characters = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var generator = SystemRandomNumberGenerator()
        return String((0..<length).map { _ in characters.randomElement(using: &generator)! })
    }

    static func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

/// Runs one Sign in with Apple request and waits for the answer.
private final class AppleSignInRunner: NSObject, ASAuthorizationControllerDelegate, ASAuthorizationControllerPresentationContextProviding {
    private var continuation: CheckedContinuation<ASAuthorizationAppleIDCredential, Error>?
    private var keepAlive: AppleSignInRunner?

    @MainActor
    func run(_ request: ASAuthorizationAppleIDRequest) async throws -> ASAuthorizationAppleIDCredential {
        try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            self.keepAlive = self
            let controller = ASAuthorizationController(authorizationRequests: [request])
            controller.delegate = self
            controller.presentationContextProvider = self
            controller.performRequests()
        }
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization) {
        if let credential = authorization.credential as? ASAuthorizationAppleIDCredential {
            continuation?.resume(returning: credential)
        } else {
            continuation?.resume(throwing: ASAuthorizationError(.failed))
        }
        continuation = nil
        keepAlive = nil
    }

    func authorizationController(controller: ASAuthorizationController, didCompleteWithError error: Error) {
        continuation?.resume(throwing: error)
        continuation = nil
        keepAlive = nil
    }

    func presentationAnchor(for controller: ASAuthorizationController) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            AuthManager.topViewController()?.view.window ?? ASPresentationAnchor()
        }
    }
}
