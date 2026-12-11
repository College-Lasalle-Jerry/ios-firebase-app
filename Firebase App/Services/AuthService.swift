import Foundation
import FirebaseAuth
import Observation

/// Wraps Firebase Auth and exposes the signed-in user plus loading/error state to SwiftUI.
/// Injected into the environment in MyApp so any view can read it.
@MainActor
// @Observable makes every stored property tracked, so SwiftUI views re-render automatically when they change.
@Observable
final class AuthService {
    /// The currently signed-in user, or nil when signed out. Only this class can change it.
    private(set) var user: User?
    /// Human-readable message shown in the UI after a failure (or a success notice).
    var errorMessage: String?
    /// True while a sign in / sign up / reset request is in flight.
    var isLoading = false

    /// Token for the auth listener; kept so the listener stays registered. Not UI state, so not observed.
    @ObservationIgnored private var handle: AuthStateDidChangeListenerHandle?

    init() {
        // Restore an existing session (Firebase persists it across launches).
        user = Auth.auth().currentUser
        // Fires on sign in, sign up and sign out. Firebase calls it on the main thread.
        handle = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            MainActor.assumeIsolated {
                self?.user = user
            }
        }
    }

    /// Signs in an existing account. On success the auth listener updates `user`.
    func signIn(email: String, password: String) async {
        await run {
            _ = try await Auth.auth().signIn(withEmail: email, password: password)
        }
    }

    /// Creates a new account; Firebase signs the user in automatically afterwards.
    func signUp(email: String, password: String) async {
        await run {
            _ = try await Auth.auth().createUser(withEmail: email, password: password)
        }
    }

    /// Sends a password reset email. The success notice reuses `errorMessage` for display.
    func resetPassword(email: String) async {
        await run {
            try await Auth.auth().sendPasswordReset(withEmail: email)
            self.errorMessage = "Password reset email sent."
        }
    }

    /// Signs out; the auth listener then sets `user` to nil, which switches RootView to the login screen.
    func signOut() {
        do {
            try Auth.auth().signOut()
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Shared loading / error handling for the async auth calls.
    private func run(_ work: () async throws -> Void) async {
        errorMessage = nil
        isLoading = true
        defer { isLoading = false }
        do {
            try await work()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
