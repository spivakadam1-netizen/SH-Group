import Combine
import SwiftUI

struct EmailCodeVerificationView: View {

    let email: String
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
        VStack(spacing: 20) {
            Image(systemName: "envelope.badge.fill")
                .font(.system(size: 52))
                .foregroundStyle(AppBrand.deepBlue)

            Text("אימות במייל")
                .font(.system(size: 28, weight: .heavy, design: .rounded))
                .foregroundStyle(AppBrand.deepBlue)

            Text("שלחנו קוד בן 6 ספרות ל-\(email)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Text("הקוד מאמת שהמייל שלך אמיתי. תקף 10 דקות.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Text("בדוק/י גם בתיקיית דואר זבל / Promotions")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            SixDigitCodeField(code: $verificationCode)
                .padding(.top, 4)

            if !errorMessage.isEmpty {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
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

            Button(resendCooldown > 0 ? "שלח קוד חדש (\(resendCooldown))" : "שלח קוד חדש בן 6 ספרות") {
                resendCode()
            }
            .buttonStyle(.bordered)
            .disabled(emailAuth.isSendingCode || resendCooldown > 0)

            Spacer()
        }
        .padding(24)
        .background(AppBrand.page)
        .navigationTitle("6 ספרות")
        .navigationBarTitleDisplayMode(.inline)
        .authBackToolbar {
            emailAuth.resetVerificationState()
            onBack()
        }
        .onReceive(timer) { _ in
            if resendCooldown > 0 {
                resendCooldown -= 1
            }
        }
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

/// מסך אימות מייל — קוד 6 ספרות או קישור (לפי מה שנשלח).
struct EmailVerificationView: View {

    let email: String
    let onVerified: () -> Void
    let onBack: () -> Void

    @ObservedObject private var emailAuth = EmailAuthService.shared

    var body: some View {
        Group {
            switch emailAuth.deliveryMode {
            case .sixDigitCode:
                EmailCodeVerificationView(
                    email: email,
                    onVerified: onVerified,
                    onBack: onBack
                )
            case .signInLink:
                EmailLinkVerificationView(
                    email: email,
                    onVerified: onVerified,
                    onBack: onBack
                )
            }
        }
    }
}
