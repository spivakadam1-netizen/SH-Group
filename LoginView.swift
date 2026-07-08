import SwiftUI
import FirebaseCore
import FirebaseFirestore

struct LoginView: View {

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var accountService: UserAccountService
    @EnvironmentObject private var locationManager: AppLocationManager
    @EnvironmentObject private var pushManager: AppPushNotificationManager
    @ObservedObject private var phoneAuth = PhoneAuthService.shared
    @ObservedObject private var emailAuth = EmailAuthService.shared

    var showsBackToRegistration = true
    var onBack: (() -> Void)?
    var onSwitchToRegister: (() -> Void)?

    @State private var email = ""
    @State private var phone = ""
    @State private var authMethod: AuthVerificationMethod = .email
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
        switch authMethod {
        case .phone:
            PhoneVerificationView(
                phone: phone,
                onVerified: {},
                onBack: {
                    showVerification = false
                    if !accountService.isFirebaseSignedIn {
                        accountService.clearLoginFlowState()
                    }
                }
            )
        case .email:
            EmailVerificationView(
                email: trimmedEmail,
                onVerified: {},
                onBack: {
                    showVerification = false
                    if !accountService.isFirebaseSignedIn {
                        accountService.clearLoginFlowState()
                    }
                }
            )
        }
    }

    private var loginForm: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                LogoMarkView(size: 84)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .shadow(color: AppBrand.deepBlue.opacity(0.14), radius: 14, y: 8)

                Text("התחברות")
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                    .foregroundStyle(AppBrand.deepBlue)
                    .frame(maxWidth: .infinity, alignment: .center)

                Text("משתמש/ת קיים/ה — מייל, טלפון, ואימות אחד (SMS או מייל)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .multilineTextAlignment(.center)
                    .padding(.bottom, 8)

                AuthMethodPicker(method: $authMethod)

                TextField("אימייל", text: $email)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.leading)
                    .environment(\.layoutDirection, .rightToLeft)

                if !email.isEmpty && !isEmailValid {
                    Text("כתובת אימייל לא תקינה")
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                TextField("טלפון", text: $phone)
                    .keyboardType(.phonePad)
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.leading)
                    .environment(\.layoutDirection, .rightToLeft)

                if !phone.isEmpty && !isPhoneValid {
                    Text("מספר טלפון חייב להתחיל ב־05 ולהכיל 10 ספרות")
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                RobotVerificationConsent(isConfirmed: $robotVerificationConfirmed)
                    .padding(.top, 4)

                if !errorMessage.isEmpty {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(.red)

                    if showSwitchToRegister {
                        Button("עבור להרשמה") {
                            onSwitchToRegister?()
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppBrand.deepBlue)
                        .buttonStyle(.plain)
                    }

                    if errorMessage.contains("התראות") {
                        Button("פתח הגדרות → התראות") {
                            pushManager.openSystemSettings()
                        }
                        .font(.caption.weight(.semibold))
                        .buttonStyle(.plain)
                    }
                }

                if !phoneAuth.sendStatusMessage.isEmpty, authMethod == .phone {
                    Text(phoneAuth.sendStatusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if !emailAuth.sendStatusMessage.isEmpty, authMethod == .email {
                    Text(emailAuth.sendStatusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Button {
                    sendVerification()
                } label: {
                    Group {
                        if isSendingCode {
                            ProgressView().tint(.white)
                        } else {
                            Text(authMethod == .phone ? "שלח קוד SMS" : "שלח אימות למייל")
                        }
                    }
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 52)
                }
                .background(canSendCode ? AppBrand.heroGradient : LinearGradient(colors: [Color.gray.opacity(0.25)], startPoint: .top, endPoint: .bottom))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .buttonStyle(.plain)
                .disabled(!canSendCode)

                Spacer(minLength: 24)
            }
            .padding(24)
        }
        .background(AppBrand.page)
        .navigationTitle("התחברות")
        .navigationBarTitleDisplayMode(.inline)
        .modifier(LoginBackToolbar(show: showsBackToRegistration) {
            if let onBack {
                onBack()
            } else {
                dismiss()
            }
        })
    }

    private func sendVerification() {
        errorMessage = ""
        showSwitchToRegister = false
        isSendingCode = true
        accountService.beginLoginFlow(email: trimmedEmail, phone: phone)

        Task { @MainActor in
            defer { isSendingCode = false }

            do {
                switch authMethod {
                case .phone:
                    try await phoneAuth.sendVerificationCode(to: phone)
                case .email:
                    try await emailAuth.sendVerificationCode(to: trimmedEmail)
                }
                showVerification = true
            } catch {
                errorMessage = error.localizedDescription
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
