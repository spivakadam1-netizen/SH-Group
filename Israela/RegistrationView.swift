import SwiftUI
import CoreLocation
import FirebaseAuth
import FirebaseCore
import FirebaseFirestore

private enum RegistrationStep {
    case form
    case phoneVerification
}

struct RegistrationView: View {

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var locationManager: AppLocationManager
    @EnvironmentObject private var accountService: UserAccountService
    @EnvironmentObject private var pushManager: AppPushNotificationManager
    @ObservedObject private var phoneAuth = PhoneAuthService.shared

    var allowSwitchToLogin = false
    var resumePhoneVerification = false
    var onSwitchToLogin: (() -> Void)?
    var onBackToEntry: (() -> Void)?

    @State private var fullName = ""
    @State private var nickname = ""
    @State private var phone = ""
    @State private var email = ""
    @State private var step: RegistrationStep = .form

    @State private var isSendingCode = false
    @State private var errorMessage = ""
    @State private var robotVerificationConfirmed = false
    @State private var termsOfUseAccepted = false
    @State private var showSwitchToLogin = false
    @State private var didStartPhoneVerification = false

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
        !trimmedFullName.isEmpty &&
        !trimmedNickname.isEmpty &&
        isPhoneValid &&
        isEmailValid &&
        !isSendingCode &&
        !accountService.isRegistrationLocked &&
        termsOfUseAccepted &&
        robotVerificationConfirmed
    }

    var body: some View {
        Group {
            switch step {
            case .form:
                registrationForm
            case .phoneVerification:
                PhoneVerificationView(
                    phone: phone,
                    channel: .whatsapp,
                    linkToExistingAccount: false,
                    onVerified: {
                        accountService.markRegistrationPhoneVerified()
                    },
                    onBack: {
                        step = .form
                        phoneAuth.resetVerificationState()
                        try? accountService.signOutForLoginOnly()
                        accountService.clearRegistrationFlowState()
                    }
                )
            }
        }
        .onAppear {
            applyReRegistrationPrefillIfNeeded()
            applyDraftIfNeeded()
            if resumePhoneVerification {
                if accountService.registrationConsentsAccepted {
                    step = .phoneVerification
                    startPhoneVerificationIfNeeded()
                } else {
                    step = .form
                }
            }
        }
    }

    private var registrationForm: some View {
        FixedScreenLayout(alignment: .top) {
            VStack(alignment: .leading, spacing: 8) {
                Text("הרשמה")
                    .font(.system(size: 34, weight: .heavy, design: .rounded))
                    .foregroundStyle(AppBrand.deepBlue)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.bottom, 4)

                if accountService.isRegistrationLocked {
                    Text("כבר קיים חשבון עם אותם פרטים. נסה/י התחברות.")
                        .font(.caption2)
                        .foregroundStyle(AppBrand.danger)
                        .frame(maxWidth: .infinity, alignment: AppPhysicalAlignment.hebrew)
                }

                AppFormTextField(
                    placeholder: "שם",
                    text: $fullName,
                    kind: .hebrew
                )

                AppFormTextField(
                    placeholder: "כינוי",
                    text: $nickname,
                    kind: .hebrew
                )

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
                        .foregroundColor(.red)
                        .frame(maxWidth: .infinity, alignment: AppPhysicalAlignment.hebrew)
                }

                AppFormTextField(
                    placeholder: "מייל",
                    text: $email,
                    kind: .latin,
                    keyboardType: UIKeyboardType.emailAddress,
                    textContentType: UITextContentType.emailAddress
                )

                if !email.isEmpty && !isEmailValid {
                    Text("אימייל לא תקין")
                        .font(.caption2)
                        .foregroundColor(.red)
                        .frame(maxWidth: .infinity, alignment: AppPhysicalAlignment.hebrew)
                }

                TermsOfUseConsent(isAccepted: $termsOfUseAccepted)

                RobotVerificationConsent(
                    isConfirmed: $robotVerificationConfirmed,
                    deliveryHint: .whatsapp
                )

                if !errorMessage.isEmpty {
                    Text(errorMessage)
                        .font(.caption2)
                        .foregroundColor(.red)
                        .lineLimit(3)
                        .minimumScaleFactor(0.85)
                        .multilineTextAlignment(.trailing)
                        .frame(maxWidth: .infinity, alignment: AppPhysicalAlignment.hebrew)

                    if showSwitchToLogin {
                        Button("עבור להתחברות") {
                            onSwitchToLogin?()
                        }
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(AppBrand.deepBlue)
                        .buttonStyle(.plain)
                        .frame(maxWidth: .infinity, alignment: AppPhysicalAlignment.hebrew)
                    }
                }

                Spacer(minLength: 0)

                Button {
                    startWhatsAppVerification()
                } label: {
                    Group {
                        if isSendingCode {
                            ProgressView()
                                .tint(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 46)
                        } else {
                            Text("שלח קוד WhatsApp")
                                .font(.headline)
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 46)
                        }
                    }
                }
                .background(canContinue ? AppBrand.heroGradient : LinearGradient(colors: [Color.gray.opacity(0.25)], startPoint: .top, endPoint: .bottom))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .buttonStyle(.plain)
                .disabled(!canContinue)

                AppAuthEntryLegalFooter()
                    .padding(.top, 8)

                if allowSwitchToLogin {
                    Button {
                        onSwitchToLogin?()
                    } label: {
                        Text("התחברות")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(AppBrand.deepBlue)
                            .frame(maxWidth: .infinity)
                            .frame(height: 42)
                            .background(Color.white)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(AppBrand.softBorder, lineWidth: 1)
                            }
                    }
                    .buttonStyle(.plain)
                    .padding(.top, 4)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .padding(.top, (onBackToEntry != nil || (!allowSwitchToLogin && !resumePhoneVerification)) ? 28 : 12)
        }
        .appReadableFormSurface()
        .background(AppBrand.page)
        .toolbar(.hidden, for: .navigationBar)
        .modifier(RegistrationBackToolbar(show: onBackToEntry != nil || (!allowSwitchToLogin && !resumePhoneVerification)) {
            if let onBackToEntry {
                onBackToEntry()
            } else {
                dismiss()
            }
        })
    }

    private func applyReRegistrationPrefillIfNeeded() {
        guard let prefill = accountService.consumeReRegistrationPrefill() else { return }

        if fullName.isEmpty { fullName = prefill.fullName }
        if nickname.isEmpty { nickname = prefill.nickname }
        if email.isEmpty { email = prefill.email }
        if phone.isEmpty { phone = prefill.phone }
        termsOfUseAccepted = false
        robotVerificationConfirmed = false
    }

    private func applyDraftIfNeeded() {
        guard let draft = accountService.pendingRegistrationDraft else { return }
        if fullName.isEmpty { fullName = draft.fullName }
        if nickname.isEmpty { nickname = draft.nickname }
        if email.isEmpty { email = draft.email }
        if phone.isEmpty { phone = draft.phone }
        let consentsAccepted = accountService.registrationConsentsAccepted
        termsOfUseAccepted = consentsAccepted
        robotVerificationConfirmed = consentsAccepted
    }

    private func startWhatsAppVerification() {
        guard termsOfUseAccepted, robotVerificationConfirmed else {
            errorMessage = "יש לאשר את תנאי השימוש ולסמן «אני לא רובוט» לפני המשך."
            return
        }

        errorMessage = ""
        showSwitchToLogin = false
        isSendingCode = true

        do {
            try accountService.beginRegistrationDraft(
                fullName: trimmedFullName,
                nickname: trimmedNickname,
                email: trimmedEmail,
                phone: phone,
                consentsAccepted: true
            )
        } catch {
            isSendingCode = false
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            return
        }

        Task { @MainActor in
            defer { isSendingCode = false }

            do {
                try await accountService.ensureRegistrationContactAvailable(
                    email: trimmedEmail,
                    phone: phone
                )
                try await phoneAuth.sendVerificationCode(to: phone, channel: .whatsapp)
                step = .phoneVerification
                didStartPhoneVerification = true
            } catch {
                if let accountError = error as? UserAccountService.UserAccountError,
                   accountError.recoveryDestination == .login {
                    showSwitchToLogin = true
                }
                errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }

    private func startPhoneVerificationIfNeeded() {
        guard !didStartPhoneVerification else { return }
        didStartPhoneVerification = true

        Task { @MainActor in
            do {
                try await phoneAuth.sendVerificationCode(to: phone, channel: .whatsapp)
            } catch {
                errorMessage = error.localizedDescription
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
