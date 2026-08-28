import SwiftUI
import UIKit
import FirebaseCore
import FirebaseFirestore
import FirebaseFunctions

struct LoginView: View {

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var accountService: UserAccountService
    @EnvironmentObject private var locationManager: AppLocationManager
    @EnvironmentObject private var pushManager: AppPushNotificationManager
    @ObservedObject private var phoneAuth = PhoneAuthService.shared

    var showsBackToRegistration = true
    var onBack: (() -> Void)?
    var onSwitchToRegister: (() -> Void)?

    @State private var email = ""
    @State private var phone = ""
    @State private var showVerification = false
    @State private var errorMessage = ""
    @State private var isSendingCode = false
    @State private var robotVerificationConfirmed = false
    @State private var showSwitchToRegister = false

    private var trimmedEmail: String {
        email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private var isPhoneValid: Bool {
        AuthValidation.isValidIsraeliMobile(phone)
    }

    private var isEmailValid: Bool {
        AuthValidation.isValidEmail(trimmedEmail)
    }

    private var canSendCode: Bool {
        isPhoneValid && isEmailValid && !isSendingCode && robotVerificationConfirmed
    }

    var body: some View {
        Group {
            if showVerification {
                verificationView
            } else {
                loginForm
            }
        }
    }

    @ViewBuilder
    private var verificationView: some View {
        PhoneVerificationView(
            phone: phone,
            channel: .whatsapp,
            onVerified: {},
            onBack: {
                showVerification = false
                if !accountService.isFirebaseSignedIn {
                    accountService.clearLoginFlowState()
                }
            }
        )
    }

    private var loginForm: some View {
        FixedScreenLayout(alignment: .top) {
            VStack(alignment: .leading, spacing: 10) {
                Text("התחברות")
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                    .foregroundStyle(AppBrand.deepBlue)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.bottom, 4)

                Text("קוד אימות יישלח ל-WhatsApp בטלפון שהזנת")
                    .font(.caption)
                    .foregroundStyle(AppTypography.secondary)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: .infinity, alignment: AppPhysicalAlignment.hebrew)

                AppFormTextField(
                    placeholder: "מייל",
                    text: $email,
                    kind: .latin,
                    keyboardType: UIKeyboardType.emailAddress,
                    textContentType: UITextContentType.emailAddress
                )

                if !email.isEmpty && !isEmailValid {
                    Text("כתובת אימייל לא תקינה")
                        .font(.caption2)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: AppPhysicalAlignment.hebrew)
                }

                AppFormTextField(
                    placeholder: "טלפון",
                    text: $phone,
                    kind: .latin,
                    keyboardType: UIKeyboardType.phonePad,
                    textContentType: UITextContentType.telephoneNumber
                )

                if !phone.isEmpty && !isPhoneValid {
                    Text("טלפון: 05 ועוד 8 ספרות")
                        .font(.caption2)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: AppPhysicalAlignment.hebrew)
                }

                RobotVerificationConsent(
                    isConfirmed: $robotVerificationConfirmed,
                    deliveryHint: .whatsapp
                )

                if !errorMessage.isEmpty {
                    Text(errorMessage)
                        .font(.caption2)
                        .foregroundStyle(.red)
                        .lineLimit(3)
                        .minimumScaleFactor(0.85)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: .infinity, alignment: AppPhysicalAlignment.hebrew)

                    if showSwitchToRegister {
                        Button("עבור להרשמה") {
                            onSwitchToRegister?()
                        }
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(AppBrand.deepBlue)
                        .buttonStyle(.plain)
                        .frame(maxWidth: .infinity, alignment: AppPhysicalAlignment.hebrew)
                    }
                }

                if !phoneAuth.sendStatusMessage.isEmpty {
                    Text(phoneAuth.sendStatusMessage)
                        .font(.caption2)
                        .appHebrewSecondaryText()
                        .lineLimit(2)
                }

                Spacer(minLength: 0)

                Button {
                    sendVerification()
                } label: {
                    Group {
                        if isSendingCode {
                            ProgressView().tint(.white)
                        } else {
                            Text("שלח קוד WhatsApp")
                        }
                    }
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                }
                .background(canSendCode ? AppBrand.heroGradient : LinearGradient(colors: [Color.gray.opacity(0.25)], startPoint: .top, endPoint: .bottom))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .buttonStyle(.plain)
                .disabled(!canSendCode)

                AppAuthEntryLegalFooter()
                    .padding(.top, 8)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .padding(.top, showsBackToRegistration ? 28 : 12)
        }
        .appReadableFormSurface()
        .background(AppBrand.page)
        .toolbar(.hidden, for: .navigationBar)
        .modifier(LoginBackToolbar(show: showsBackToRegistration) {
            if let onBack {
                onBack()
            } else {
                dismiss()
            }
        })
        .onAppear {
            pushManager.refreshAuthorizationStatus()
        }
    }

    private func sendVerification() {
        errorMessage = ""
        showSwitchToRegister = false
        isSendingCode = true
        accountService.beginLoginFlow(email: trimmedEmail, phone: phone)

        Task { @MainActor in
            defer { isSendingCode = false }

            do {
                try await accountService.ensureLoginCredentialsValid(
                    email: trimmedEmail,
                    phone: phone
                )
                try await phoneAuth.sendVerificationCode(to: phone, channel: .whatsapp)
                showVerification = true
            } catch {
                errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                let nsError = error as NSError
                if nsError.domain == FunctionsErrorDomain,
                   FunctionsErrorCode(rawValue: nsError.code) == .notFound {
                    showSwitchToRegister = true
                } else if let accountError = error as? UserAccountService.UserAccountError,
                          accountError.recoveryDestination == .register {
                    showSwitchToRegister = true
                }
                if errorMessage.contains("התראות") || errorMessage.contains("Push") || errorMessage.contains("WhatsApp") {
                    // surfaced below via settings button
                }
            }
        }
    }
}

private struct LoginBackToolbar: ViewModifier {
    let show: Bool
    let action: () -> Void

    func body(content: Content) -> some View {
        if show {
            content.authBackToolbar(action: action)
        } else {
            content
        }
    }
}

#Preview {
    NavigationStack {
        LoginView()
            .environmentObject(UserAccountService.shared)
            .environmentObject(AppLocationManager())
    }
}
