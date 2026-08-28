import Combine
import SwiftUI

struct PhoneVerificationView: View {

    enum Channel {
        case sms
        case whatsapp

        var deliveryLabel: String {
            switch self {
            case .sms:
                return "SMS"
            case .whatsapp:
                return "ב-WhatsApp"
            }
        }

        var screenTitle: String {
            switch self {
            case .sms:
                return "אימות טלפון"
            case .whatsapp:
                return "אימות ב-WhatsApp"
            }
        }

        var navigationTitle: String {
            switch self {
            case .sms:
                return "קוד אימות"
            case .whatsapp:
                return "אימות WhatsApp"
            }
        }
    }

    let phone: String
    var channel: Channel = .whatsapp
    var linkToExistingAccount = false
    let onVerified: () -> Void
    let onBack: () -> Void

    @ObservedObject private var phoneAuth = PhoneAuthService.shared

    @State private var verificationCode = ""
    @State private var errorMessage = ""
    @State private var resendCooldown = 0

    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var canVerify: Bool {
        verificationCode.filter(\.isNumber).count == 6 && !phoneAuth.isVerifyingCode
    }

    private var resendButtonTitle: String {
        channel == .whatsapp ? "שלח קוד WhatsApp מחדש" : "שלח קוד מחדש"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(channel.screenTitle)
                .font(.system(size: 24, weight: .heavy, design: .rounded))
                .foregroundStyle(AppBrand.deepBlue)
                .frame(maxWidth: .infinity, alignment: .center)

            Text("קוד אימות \(channel.deliveryLabel) נשלח ל-\(phone)")
                .font(.caption)
                .appHebrewSecondaryText()
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity, alignment: .center)
                .lineLimit(2)
                .minimumScaleFactor(0.85)

            SixDigitCodeField(code: $verificationCode, showsHint: false)

            if !errorMessage.isEmpty {
                Text(errorMessage)
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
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
                .frame(height: 46)
            }
            .background(canVerify ? AppBrand.heroGradient : LinearGradient(colors: [Color.gray.opacity(0.25)], startPoint: .top, endPoint: .bottom))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .buttonStyle(.plain)
            .disabled(!canVerify)

            Button(resendCooldown > 0 ? "שלח שוב (\(resendCooldown))" : resendButtonTitle) {
                resendCode()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .disabled(phoneAuth.isSendingCode || resendCooldown > 0)

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .appReadableFormSurface()
        .background(AppBrand.page)
        .navigationTitle(channel.navigationTitle)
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
                if linkToExistingAccount {
                    try await phoneAuth.verifyAndLinkPhone(verificationCode)
                } else {
                    _ = try await phoneAuth.verifyCode(verificationCode)
                }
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
                let authChannel: PhoneAuthService.VerificationChannel = channel == .whatsapp ? .whatsapp : .sms
                try await phoneAuth.sendVerificationCode(to: phone, channel: authChannel)
                resendCooldown = 30
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
