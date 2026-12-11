import SwiftUI

/// Login screen that doubles as the sign-up screen, toggled by `isSignUp`.
struct AuthView: View {
    @Environment(AuthService.self) private var auth

    @State private var email = ""
    @State private var password = ""
    /// false = sign in mode, true = create account mode.
    @State private var isSignUp = false

    /// Basic client-side validation (Firebase requires passwords of 6+ characters).
    private var canSubmit: Bool {
        email.contains("@") && password.count >= 6 && !auth.isLoading
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Email", text: $email)
                        .keyboardType(.emailAddress)
                        .textContentType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    SecureField("Password (min 6 characters)", text: $password)
                        .textContentType(isSignUp ? .newPassword : .password)
                }

                // Only shown when the last auth request failed (or a reset email was sent).
                if let message = auth.errorMessage {
                    Section {
                        Text(message)
                            .foregroundStyle(.red)
                            .font(.footnote)
                    }
                }

                Section {
                    // Main action: signs up or signs in depending on the mode.
                    Button {
                        Task {
                            if isSignUp {
                                await auth.signUp(email: email, password: password)
                            } else {
                                await auth.signIn(email: email, password: password)
                            }
                        }
                    } label: {
                        HStack {
                            Spacer()
                            if auth.isLoading {
                                ProgressView()
                            } else {
                                Text(isSignUp ? "Create account" : "Sign in").bold()
                            }
                            Spacer()
                        }
                    }
                    .disabled(!canSubmit)

                    // Switch between modes and clear any stale error.
                    Button(isSignUp ? "I already have an account" : "Create a new account") {
                        isSignUp.toggle()
                        auth.errorMessage = nil
                    }

                    // Password reset only makes sense when signing in.
                    if !isSignUp {
                        Button("Forgot password?") {
                            Task { await auth.resetPassword(email: email) }
                        }
                        .disabled(!email.contains("@"))
                    }
                }
            }
            .navigationTitle(isSignUp ? "Sign up" : "Sign in")
        }
    }
}
