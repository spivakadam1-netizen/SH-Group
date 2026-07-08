import Combine
import FirebaseAuth
import SwiftUI

struct EmailLinkVerificationView: View {

    let email: String
    let onVerified: () -> Void
    let onBack: () -> Void

    @ObservedObject private var emailAuth = EmailAuthService.shared

    @State private var errorMessage = ""
    @State private var resendCooldown = 0

    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "envelope.badge.fill")
                .font(.system(size: 52))
                .foregroundStyle(AppBrand.deepBlue)

            Text("אימות במייל")
                .font(.system(size: 28, weight: .heavy, design: .rounded))
                .foregroundStyle(AppBrand.deepBlue)

            Text("שלחנו קישור אימות ל-\(email)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Text("פתח/י את המייל, לחץ/י על הקישור — האפליקציה תיפתח ותמשיך אוטומטית.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Text("בדוק/י גם דואר זבל / Promotions")
                .font(.caption)
                .foregroundStyle(.secondary)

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

            Spacer()
        }
        .padding(24)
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
