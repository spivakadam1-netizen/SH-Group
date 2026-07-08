import SwiftUI
import CoreLocation
import FirebaseAuth
import FirebaseCore
import FirebaseFirestore

struct RegistrationView: View {

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var locationManager: AppLocationManager
    @EnvironmentObject private var accountService: UserAccountService
    @EnvironmentObject private var pushManager: AppPushNotificationManager
    @ObservedObject private var phoneAuth = PhoneAuthService.shared
    @ObservedObject private var emailAuth = EmailAuthService.shared

    var allowSwitchToLogin = false
    var resumeAfterAuth = false
    var onSwitchToLogin: (() -> Void)?

    @State private var fullName = ""
    @State private var nickname = ""
    @State private var phone = ""
    @State private var email = ""
    @State private var authMethod: AuthVerificationMethod = .email

    @State private var isSendingCode = false
    @State private var errorMessage = ""
    @State private var showVerification = false
    @State private var robotVerificationConfirmed = false
    @State private var showSwitchToLogin = false

    var isPhoneValid: Bool {
        AuthValidation.isValidIsraeliMobile(phone)
    }

    var isEmailValid: Bool {
        AuthValidation.isValidEmail(trimmedEmail)
    }

    private var trimmedFullName: String {
        fullName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedNickname: String {
        nickname.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedEmail: String {
        email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    var canContinue: Bool {
        let baseValid =
            !trimmedFullName.isEmpty &&
            !trimmedNickname.isEmpty &&
            isPhoneValid &&
            isEmailValid &&
            !isSendingCode &&
            !accountService.isRegistrationLocked

        if resumeAfterAuth {
            return baseValid
        }

        return baseValid && robotVerificationConfirmed
    }

    private var primaryButtonTitle: String {
        if resumeAfterAuth {
            return "שמור והמשך לתעודת זהות"
        }
        return authMethod == .phone ? "שלח קוד SMS" : "שלח אימות למייל"
    }

    var body: some View {
        Group {
            if showVerification {
                verificationView
            } else {
                registrationForm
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
                        accountService.clearRegistrationFlowState()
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
                        accountService.clearRegistrationFlowState()
                    }
                }
            )
        }
    }

    private var registrationForm: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {

                LogoMarkView(size: 84)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .shadow(color: AppBrand.deepBlue.opacity(0.14), radius: 14, y: 8)

                Text("ישראלה")
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                    .foregroundStyle(AppBrand.deepBlue)
                    .frame(maxWidth: .infinity, alignment: .center)

                Text(resumeAfterAuth ? "השלמת הרשמה" : "יצירת חשבון חדש")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.bottom, 4)

                if resumeAfterAuth {
                    Text("האימות הצליח. מלא/י את הפרטים — אחר כך ת.ז. או דרכון, ואישור מפעיל.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                } else {
                    Text("שלב 1 מתוך 3 — פרטים אישיים")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(AppBrand.deepBlue)
                        .frame(maxWidth: .infinity)
                    Text("שם מלא, מייל, טלפון → אימות → ת.ז./דרכון → אישור")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                }

                if !resumeAfterAuth {
                    AuthMethodPicker(method: $authMethod)
                        .padding(.bottom, 8)
                }

                if accountService.isRegistrationLocked {
                    Text("כבר קיים חשבון בתהליך אישור. השתמש בהתחברות.")
                        .font(.caption)
                        .foregroundStyle(AppBrand.danger)
                        .frame(maxWidth: .infinity, alignment: .center)
                }

                TextField("שם מלא", text: $fullName)
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.leading)
                    .environment(\.layoutDirection, .rightToLeft)

                TextField("כינוי", text: $nickname)
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.leading)
                    .environment(\.layoutDirection, .rightToLeft)

                Text("אפשר לשנות את הכינוי בכל עת מהפרופיל.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                TextField("טלפון", text: $phone)
                    .keyboardType(.phonePad)
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.leading)
                    .environment(\.layoutDirection, .rightToLeft)

                if !phone.isEmpty && !isPhoneValid {
                    Text("מספר טלפון חייב להתחיל ב־05 ולהכיל 10 ספרות")
                        .font(.caption)
                        .foregroundColor(.red)
                }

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
                        .foregroundColor(.red)
                }

                if !resumeAfterAuth {
                    RobotVerificationConsent(isConfirmed: $robotVerificationConfirmed)
                        .padding(.top, 4)
                }

                if !errorMessage.isEmpty {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundColor(.red)

                    if showSwitchToLogin {
                        Button("עבור להתחברות") {
                            onSwitchToLogin?()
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
                        .frame(maxWidth: .infinity, alignment: .center)
                }

                if !emailAuth.sendStatusMessage.isEmpty, authMethod == .email {
                    Text(emailAuth.sendStatusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                }

                Button {
                    if resumeAfterAuth {
                        completeRegistration()
                    } else {
                        sendVerification()
                    }
                } label: {
                    Group {
                        if isSendingCode {
                            ProgressView()
                                .tint(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 52)
                        } else {
                            Text(primaryButtonTitle)
                                .font(.headline)
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 52)
                        }
                    }
                }
                .background(canContinue ? AppBrand.heroGradient : LinearGradient(colors: [Color.gray.opacity(0.25)], startPoint: .top, endPoint: .bottom))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .buttonStyle(.plain)
                .disabled(!canContinue)
                .padding(.top, 10)

                if allowSwitchToLogin {
                    Button {
                        onSwitchToLogin?()
                    } label: {
                        Text("כבר רשום? התחברות")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppBrand.deepBlue)
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 8)
                }

                Spacer(minLength: 24)
            }
            .padding(24)
        }
        .background(AppBrand.page)
        .navigationTitle(resumeAfterAuth ? "השלמת הרשמה" : "הרשמה")
        .navigationBarTitleDisplayMode(.inline)
        .modifier(RegistrationBackToolbar(show: !allowSwitchToLogin && !resumeAfterAuth) { dismiss() })
        .onAppear {
            guard resumeAfterAuth else { return }
            if email.isEmpty, let authEmail = Auth.auth().currentUser?.email {
                email = authEmail
            }
            robotVerificationConfirmed = true
        }
    }

    private func sendVerification() {
        errorMessage = ""
        showSwitchToLogin = false
        isSendingCode = true

        accountService.beginRegistrationDraft(
            fullName: trimmedFullName,
            nickname: trimmedNickname,
            email: trimmedEmail,
            phone: phone
        )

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

    private func completeRegistration() {
        Task { @MainActor in
            do {
                if resumeAfterAuth {
                    try await accountService.completeRegistration(
                        fullName: trimmedFullName,
                        nickname: trimmedNickname,
                        email: trimmedEmail,
                        phone: phone,
                        locationManager: locationManager
                    )
                } else {
                    try await accountService.finishPendingRegistrationIfNeeded(
                        locationManager: locationManager
                    )
                }
            } catch {
                if let accountError = error as? UserAccountService.UserAccountError,
                   accountError.recoveryDestination == .login {
                    showSwitchToLogin = true
                }
                errorMessage = error.localizedDescription
                showVerification = false
            }
        }
    }
}

private struct RegistrationBackToolbar: ViewModifier {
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
        RegistrationView()
            .environmentObject(AppLocationManager())
            .environmentObject(UserAccountService.shared)
    }
}
