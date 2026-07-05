import SwiftUI
import CoreLocation
import FirebaseCore
import FirebaseFirestore

struct RegistrationView: View {

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var locationManager: AppLocationManager
    @EnvironmentObject private var accountService: UserAccountService
    @ObservedObject private var phoneAuth = PhoneAuthService.shared

    @State private var fullName = ""
    @State private var nickname = ""
    @State private var phone = ""
    @State private var email = ""

    @State private var isSendingCode = false
    @State private var errorMessage = ""
    @State private var showVerification = false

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
        !accountService.isRegistrationLocked
    }

    var body: some View {
        Group {
            if showVerification {
                PhoneVerificationView(
                    phone: phone,
                    onVerified: completeRegistration,
                    onBack: { showVerification = false }
                )
            } else {
                registrationForm
            }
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

                Text("יצירת חשבון חדש")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.bottom, 12)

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

                if !errorMessage.isEmpty {
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundColor(.red)
                }

                Button {
                    sendVerificationCode()
                } label: {
                    Group {
                        if isSendingCode {
                            ProgressView()
                                .tint(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 52)
                        } else {
                            Text("שלח קוד אימות")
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

                Spacer(minLength: 24)
            }
            .padding(24)
        }
        .background(AppBrand.page)
        .navigationTitle("הרשמה")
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

    private func completeRegistration() {
        Task { @MainActor in
            do {
                try await accountService.completeRegistration(
                    fullName: trimmedFullName,
                    nickname: trimmedNickname,
                    email: trimmedEmail,
                    phone: phone,
                    locationManager: locationManager
                )
            } catch {
                errorMessage = error.localizedDescription
                showVerification = false
            }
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
