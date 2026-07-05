import Combine
import SwiftUI

struct PhoneVerificationView: View {

    let phone: String
    let onVerified: () -> Void
    let onBack: () -> Void

    @ObservedObject private var phoneAuth = PhoneAuthService.shared

    @State private var verificationCode = ""
    @State private var errorMessage = ""
    @State private var resendCooldown = 0

    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var canVerify: Bool {
        verificationCode.filter(\.isNumber).count >= 4 && !phoneAuth.isVerifyingCode
    }

    var body: some View {
        VStack(spacing: 20) {
            Text("אימות טלפון")
                .font(.system(size: 28, weight: .heavy, design: .rounded))
                .foregroundStyle(AppBrand.deepBlue)

            Text("שלחנו קוד SMS ל-\(phone)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            TextField("קוד אימות", text: $verificationCode)
                .keyboardType(.numberPad)
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.center)
                .environment(\.layoutDirection, .leftToRight)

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
                    if phoneAuth.isVerifyingCode {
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

            Button(resendCooldown > 0 ? "שלח שוב (\(resendCooldown))" : "שלח קוד מחדש") {
                resendCode()
            }
            .buttonStyle(.bordered)
            .disabled(phoneAuth.isSendingCode || resendCooldown > 0)

            Spacer()
        }
        .padding(24)
        .background(AppBrand.page)
        .navigationTitle("קוד אימות")
        .navigationBarTitleDisplayMode(.inline)
        .authBackToolbar {
            phoneAuth.resetVerificationState()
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
                _ = try await phoneAuth.verifyCode(verificationCode)
                phoneAuth.resetVerificationState()
                onVerified()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func resendCode() {
        errorMessage = ""

        Task { @MainActor in
            do {
                try await phoneAuth.sendVerificationCode(to: phone)
                resendCooldown = 30
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
