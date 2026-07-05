import SwiftUI
import FirebaseCore
import FirebaseFirestore

struct LoginView: View {

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var accountService: UserAccountService
    @EnvironmentObject private var locationManager: AppLocationManager
    @ObservedObject private var phoneAuth = PhoneAuthService.shared

    @State private var email = ""
    @State private var phone = ""
    @State private var showVerification = false
    @State private var errorMessage = ""
    @State private var isSendingCode = false
    @State private var developerCode = ""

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
        isPhoneValid && isEmailValid && !isSendingCode
    }

    var body: some View {
        Group {
            if showVerification {
                PhoneVerificationView(
                    phone: phone,
                    onVerified: completeLogin,
                    onBack: { showVerification = false }
                )
            } else {
                loginForm
            }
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

                Text("משתמש מאושר ייכנס ישירות למסך הראשי אחרי אימות SMS")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .multilineTextAlignment(.center)
                    .padding(.bottom, 8)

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

                if !errorMessage.isEmpty {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                Button {
                    sendVerificationCode()
                } label: {
                    Group {
                        if isSendingCode {
                            ProgressView().tint(.white)
                        } else {
                            Text("שלח קוד אימות")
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

                #if DEBUG
                #if targetEnvironment(simulator)
                Divider()
                    .padding(.vertical, 4)

                SecureField("קוד פיתוח", text: $developerCode)
                    .textFieldStyle(.roundedBorder)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                Button {
                    signInWithDeveloperCode()
                } label: {
                    Text("כניסה עם קוד פיתוח")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                }
                .buttonStyle(.bordered)
                .disabled(developerCode.isEmpty)
                #endif
                #endif

                Spacer(minLength: 24)
            }
            .padding(24)
        }
        .background(AppBrand.page)
        .navigationTitle("התחברות")
        .navigationBarTitleDisplayMode(.inline)
        .authBackToolbar { dismiss() }
    }

    private func sendVerificationCode() {
        errorMessage = ""
        isSendingCode = true

        Task { @MainActor in
            do {
                try await phoneAuth.sendVerificationCode(to: phone)
                showVerification = true
            } catch {
                errorMessage = error.localizedDescription
            }
            isSendingCode = false
        }
    }

    private func completeLogin() {
        Task { @MainActor in
            do {
                try await accountService.completeLogin(
                    email: trimmedEmail,
                    phone: phone,
                    locationManager: locationManager
                )
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
                showVerification = false
            }
        }
    }

    #if DEBUG
    #if targetEnvironment(simulator)
    private func signInWithDeveloperCode() {
        errorMessage = ""

        guard accountService.signInSimulatorWithDeveloperCode(developerCode) else {
            errorMessage = "קוד הפיתוח שגוי."
            return
        }

        dismiss()
    }
    #endif
    #endif
}

#Preview {
    NavigationStack {
        LoginView()
            .environmentObject(UserAccountService.shared)
            .environmentObject(AppLocationManager())
    }
}
