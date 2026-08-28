import Combine
import FirebaseAuth
import SwiftUI

struct EmailLinkVerificationView: View {

    let email: String
    var nextStepHint: String? = nil
    let onVerified: () -> Void
    let onBack: () -> Void

    @ObservedObject private var emailAuth = EmailAuthService.shared

    @State private var errorMessage = ""
    @State private var resendCooldown = 0

    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Image(systemName: "envelope.badge.fill")
                .font(.system(size: 40))
                .foregroundStyle(AppBrand.deepBlue)
                .frame(maxWidth: .infinity, alignment: .center)

            Text("אימות במייל")
                .font(.system(size: 24, weight: .heavy, design: .rounded))
                .foregroundStyle(AppBrand.deepBlue)
                .frame(maxWidth: .infinity, alignment: .center)

            Text("קישור אימות נשלח ל-\(email)")
                .font(.caption)
                .appHebrewSecondaryText()
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, alignment: .center)
                .lineLimit(2)
                .minimumScaleFactor(0.85)

            if let nextStepHint, !nextStepHint.isEmpty {
                Text(nextStepHint)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppBrand.deepBlue)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, alignment: .center)
            }

            if emailAuth.isSigningIn {
                ProgressView("ממתין לאימות...")
                    .font(.caption)
            }

            if !errorMessage.isEmpty {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }

            Button(resendCooldown > 0 ? "שלח שוב (\(resendCooldown))" : "שלח קישור מחדש") {
                resendLink()
            }
            .buttonStyle(.bordered)
            .disabled(emailAuth.isSendingCode || resendCooldown > 0)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .appReadableFormSurface()
        .background(AppBrand.page)
        .navigationTitle("קישור במייל")
        .navigationBarTitleDisplayMode(.inline)
        .authBackToolbar {
            emailAuth.resetVerificationState()
            onBack()
        }
        .onAppear {
            checkSignedIn()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            checkSignedIn()
        }
        .onReceive(timer) { _ in
            if resendCooldown > 0 {
                resendCooldown -= 1
            }
            checkSignedIn()
        }
    }

    private func checkSignedIn() {
        guard Auth.auth().currentUser != nil else { return }
        emailAuth.resetVerificationState()
        onVerified()
    }

    private func resendLink() {
        errorMessage = ""

        Task { @MainActor in
            do {
                try await emailAuth.sendVerificationCode(to: email)
                resendCooldown = 30
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
