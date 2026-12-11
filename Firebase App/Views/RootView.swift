import SwiftUI
import FirebaseAuth

/// Switches between the login screen and the app based on auth state.
struct RootView: View {
    @Environment(AuthService.self) private var auth

    var body: some View {
        Group {
            if let user = auth.user {
                ItemListView(userId: user.uid, email: user.email ?? "")
            } else {
                AuthView()
            }
        }
        // Animate the transition when the user signs in or out.
        .animation(.default, value: auth.user?.uid)
    }
}
