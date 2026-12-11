import SwiftUI
import FirebaseCore

/// App entry point: configures Firebase and shares one AuthService with every view.
@main struct MyApp: App {
    
    @State private var auth: AuthService
    
    init() {
        // Must run before any Firebase service (Auth, Firestore, Storage) is touched.
        FirebaseApp.configure()
        // Created after configure() because AuthService talks to Firebase Auth in its init.
        _auth = State(initialValue: AuthService())
    }
    
    
    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(auth) // makes AuthService available via @Environment
        }
    }
}
