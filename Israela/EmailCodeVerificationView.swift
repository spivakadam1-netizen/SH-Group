import Combine
import FirebaseAuth
import SwiftUI

struct EmailCodeVerificationView: View {

    let email: String
    var nextStepHint: String? = nil
    var alsoSentSignInLink = false
    let onVerified: () -> Void
    let onBack: () -> Void

    @ObservedObject private var emailAuth = EmailAuthService.shared

    @State private var verificationCode = ""
    @State private var errorMessage = ""
    @State private var resendCooldown = 0

    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var canVerify: Bool {
        AuthValidation.isValidSixDigitVerificationCode(verificationCode) && !emailAuth.isVerifyingCode
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("אימות מייל")
                .font(.system(size: 34, weight: .heavy, design: .rounded))
                .foregroundStyle(AppBrand.deepBlue)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.top, 28)

            Text("קוד בן 6 ספרות נשלח ל-\(email)")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(AppBrand.secondaryText)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, alignment: .center)

            if alsoSentSignInLink {
                Text("אם קיבלת גם קישור במייל — אפשר ללחוץ עליו, או להזין כאן את הקוד.")
                    .font(.caption)
                    .foregroundStyle(AppBrand.deepBlue)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, alignment: .center)
            }

            Text("בדוק/י גם בתיקיית ספאם / דואר זבל")
                .font(.caption2)
                .foregroundStyle(AppTypography.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, alignment: .center)

            if let nextStepHint, !nextStepHint.isEmpty {
                Text(nextStepHint)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppBrand.deepBlue)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, alignment: .center)
            }

            SixDigitCodeField(code: $verificationCode, showsHint: true)
                .padding(.top, 8)

            if !errorMessage.isEmpty {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, alignment: .center)
            }

            Button {
                verifyCode()
            } label: {
                Group {
                    if emailAuth.isVerifyingCode {
                        ProgressView().tint(.white)
                    } else {
                        Text("אמת והמשך")
                    }
                }
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
            }
            .background(canVerify ? AppBrand.heroGradient : LinearGradient(colors: [Color.gray.opacity(0.25)], startPoint: .top, endPoint: .bottom))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .buttonStyle(.plain)
            .disabled(!canVerify)

            Button(resendCooldown > 0 ? "שליחה חוזרת (\(resendCooldown))" : "שליחה חוזרת") {
                resendCode()
            }
            .buttonStyle(.bordered)
            .frame(maxWidth: .infinity)
            .disabled(emailAuth.isSendingCode || resendCooldown > 0)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .appReadableFormSurface()
        .background(AppBrand.page)
        .toolbar(.hidden, for: .navigationBar)
        .authBackToolbar {
            emailAuth.resetVerificationState()
            onBack()
        }
        .onAppear {
            checkSignedInFromLink()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            checkSignedInFromLink()
        }
        .onReceive(timer) { _ in
            if resendCooldown > 0 {
                resendCooldown -= 1
            }
            checkSignedInFromLink()
        }
    }

    private func checkSignedInFromLink() {
        guard alsoSentSignInLink, Auth.auth().currentUser != nil else { return }
        emailAuth.resetVerificationState()
        onVerified()
    }

    private func verifyCode() {
        errorMessage = ""

        Task { @MainActor in
            do {
                try await emailAuth.verifyCode(verificationCode, for: email)
                onVerified()
            } catch {
                errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    private func resendCode() {
        errorMessage = ""
        verificationCode = ""

        Task { @MainActor in
            do {
                try await emailAuth.sendVerificationCode(to: email)
                resendCooldown = 30
            } catch {
                errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }
}

/// מסך אימות מייל — תמיד עם שדה קוד 6 ספרות; אם נשלח גם קישור — מוצג כהסבר.
struct EmailVerificationView: View {

    let email: String
    var nextStepHint: String? = nil
    let onVerified: () -> Void
    let onBack: () -> Void

    @ObservedObject private var emailAuth = EmailAuthService.shared

    var body: some View {
        EmailCodeVerificationView(
            email: email,
            nextStepHint: nextStepHint,
            alsoSentSignInLink: emailAuth.deliveryMode == .signInLink,
            onVerified: onVerified,
            onBack: onBack
        )
    }
}
