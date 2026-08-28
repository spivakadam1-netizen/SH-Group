import FirebaseCore
import FirebaseFunctions
import SwiftUI

struct ProfileContactChangeView: View {

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var accountService: UserAccountService

    let profile: RegisteredUserProfile
    var initialField: ProfileContactField? = nil

    @State private var step: Step = .chooseField
    @State private var selectedField: ProfileContactField?
    @State private var reauthCode = ""
    @State private var reauthToken = ""
    @State private var newValue = ""
    @State private var newValueCode = ""
    @State private var statusMessage = ""
    @State private var errorMessage = ""
    @State private var isWorking = false
    @State private var maskedDestination = ""

    private enum Step {
        case chooseField
        case verifyIdentity
        case enterNewValue
        case verifyNewValue
        case done
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch step {
                    case .chooseField:
                        chooseFieldStep
                    case .verifyIdentity:
                        verifyIdentityStep
                    case .enterNewValue:
                        enterNewValueStep
                    case .verifyNewValue:
                        verifyNewValueStep
                    case .done:
                        doneStep
                    }

                    if !errorMessage.isEmpty {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
                .padding(20)
            }
            .background(AppBrand.page)
            .appReadableFormSurface()
            .navigationTitle("החלפת פרטים")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("סגור") {
                        dismiss()
                    }
                }
            }
            .onAppear {
                if let initialField, step == .chooseField {
                    beginChange(field: initialField)
                }
            }
        }
    }

    private var chooseFieldStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("מה תרצה/י להחליף?")
                .font(.title3.weight(.bold))
                .appHebrewHeadline()

            Text("לפני השינוי נאמת את הפרט השני — להחלפת טלפון נאמת מייל, ולהחלפת מייל נאמת טלפון.")
                .font(.caption)
                .appHebrewSecondaryText()

            Button {
                beginChange(field: .phone)
            } label: {
                Label("החלף טלפון", systemImage: "phone.fill")
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
            }
            .buttonStyle(.borderedProminent)

            Text("מייל נוכחי: \(displayEmail)")
                .font(.caption)
                .appHebrewSecondaryText()

            Button {
                beginChange(field: .email)
            } label: {
                Label("החלף מייל", systemImage: "envelope.fill")
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
            }
            .buttonStyle(.bordered)

            Text("טלפון נוכחי: \(displayPhone)")
                .font(.caption)
                .appHebrewSecondaryText()
        }
    }

    private var verifyIdentityStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(identityVerificationTitle)
                .font(.headline)
                .appHebrewHeadline()

            Text(identityVerificationSubtitle)
                .font(.caption)
                .appHebrewSecondaryText()

            if !maskedDestination.isEmpty {
                Text("נשלח אל: \(maskedDestination)")
                    .font(.caption.weight(.semibold))
            }

            SixDigitCodeField(code: $reauthCode)

            Button {
                sendReauthCode()
            } label: {
                Group {
                    if isWorking {
                        ProgressView()
                    } else {
                        Text("שלח קוד אימות")
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 46)
            }
            .buttonStyle(.bordered)

            Button {
                verifyReauthCode()
            } label: {
                Text("אמת והמשך")
                    .font(.headline)
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 46)
                    .background(canVerifyReauth ? AppBrand.heroGradient : LinearGradient(colors: [Color.gray.opacity(0.25)], startPoint: .top, endPoint: .bottom))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(!canVerifyReauth || isWorking)
        }
    }

    private var enterNewValueStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(selectedField == .phone ? "הזן/י טלפון חדש" : "הזן/י מייל חדש")
                .font(.headline)
                .appHebrewHeadline()

            AppFormTextField(
                placeholder: selectedField == .phone ? "טלפון" : "אימייל",
                text: $newValue,
                kind: .latin,
                keyboardType: selectedField == .phone ? .phonePad : .emailAddress,
                textContentType: selectedField == .phone ? .telephoneNumber : .emailAddress
            )

            Button {
                sendNewContactCode()
            } label: {
                Group {
                    if isWorking {
                        ProgressView().tint(.white)
                    } else {
                        Text("שלח קוד לפרט החדש")
                    }
                }
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background(canSendNewCode ? AppBrand.heroGradient : LinearGradient(colors: [Color.gray.opacity(0.25)], startPoint: .top, endPoint: .bottom))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(!canSendNewCode || isWorking)
        }
    }

    private var verifyNewValueStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("אימות הפרט החדש")
                .font(.headline)
                .appHebrewHeadline()

            Text("הזן/י את הקוד שנשלח ל-\(newValue.trimmingCharacters(in: .whitespacesAndNewlines))")
                .font(.caption)
                .appHebrewSecondaryText()

            SixDigitCodeField(code: $newValueCode)

            Button {
                confirmContactChange()
            } label: {
                Group {
                    if isWorking {
                        ProgressView().tint(.white)
                    } else {
                        Text("שמור את השינוי")
                    }
                }
                .font(.headline)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 46)
                .background(canConfirmChange ? AppBrand.heroGradient : LinearGradient(colors: [Color.gray.opacity(0.25)], startPoint: .top, endPoint: .bottom))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(!canConfirmChange || isWorking)
        }
    }

    private var doneStep: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 52))
                .foregroundStyle(AppBrand.success)

            Text(statusMessage)
                .font(.headline)
                .multilineTextAlignment(.center)

            Button("סגור") {
                dismiss()
            }
            .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 24)
    }

    private var displayPhone: String {
        let phone = profile.resolvedPhone.trimmingCharacters(in: .whitespacesAndNewlines)
        return phone.isEmpty ? "—" : phone
    }

    private var displayEmail: String {
        let email = profile.resolvedEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        return email.isEmpty ? "—" : email
    }

    private var normalizedProfileEmail: String {
        displayEmail.lowercased()
    }

    private var normalizedProfilePhone: String {
        UserAccountService.normalizedPhone(displayPhone)
    }

    private var identityVerificationTitle: String {
        selectedField == .phone ? "אימות מייל לפני החלפת טלפון" : "אימות טלפון לפני החלפת מייל"
    }

    private var identityVerificationSubtitle: String {
        if selectedField == .phone {
            return "נשלח קוד למייל \(displayEmail) כדי לוודא שזה את/ה."
        }
        return "נשלח קוד WhatsApp ל-\(displayPhone) כדי לוודא שזה את/ה."
    }

    private var canVerifyReauth: Bool {
        AuthValidation.isValidSixDigitVerificationCode(reauthCode)
    }

    private var canSendNewCode: Bool {
        guard let selectedField else { return false }
        let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
        switch selectedField {
        case .phone:
            return AuthValidation.isValidIsraeliMobile(trimmed)
        case .email:
            return AuthValidation.isValidEmail(trimmed.lowercased())
        }
    }

    private var canConfirmChange: Bool {
        AuthValidation.isValidSixDigitVerificationCode(newValueCode)
    }

    private func beginChange(field: ProfileContactField) {
        errorMessage = ""
        selectedField = field
        reauthCode = ""
        newValue = ""
        newValueCode = ""
        reauthToken = ""
        maskedDestination = ""
        step = .verifyIdentity
        sendReauthCode()
    }

    private func sendReauthCode() {
        guard FirebaseApp.app() != nil else {
            errorMessage = "אין חיבור לשרת."
            return
        }

        isWorking = true
        errorMessage = ""

        Task { @MainActor in
            defer { isWorking = false }
            do {
                if selectedField == .phone {
                    guard AuthValidation.isValidEmail(normalizedProfileEmail) else {
                        errorMessage = "לא נמצא מייל בפרופיל."
                        return
                    }
                    try await EmailAuthService.shared.sendProfileVerificationCode(to: normalizedProfileEmail)
                    maskedDestination = maskEmail(normalizedProfileEmail)
                } else {
                    guard AuthValidation.isValidIsraeliMobile(normalizedProfilePhone) else {
                        errorMessage = "לא נמצא טלפון בפרופיל."
                        return
                    }
                    try await PhoneAuthService.shared.sendProfileVerificationCode(to: normalizedProfilePhone)
                    maskedDestination = maskPhone(normalizedProfilePhone)
                }
            } catch {
                errorMessage = ProfileContactChangeService.message(for: error)
            }
        }
    }

    private func verifyReauthCode() {
        guard FirebaseApp.app() != nil else {
            errorMessage = "אין חיבור לשרת."
            return
        }

        isWorking = true
        errorMessage = ""

        Task { @MainActor in
            defer { isWorking = false }
            do {
                let idToken = try await accountService.ensureFreshIDTokenForCloudCall()
                let token: String?

                if selectedField == .phone {
                    token = try await EmailAuthService.shared.verifyProfileCode(
                        reauthCode,
                        for: normalizedProfileEmail,
                        idToken: idToken,
                        issueReauthToken: true
                    )
                } else {
                    token = try await PhoneAuthService.shared.verifyProfileCode(
                        reauthCode,
                        for: normalizedProfilePhone,
                        idToken: idToken,
                        issueReauthToken: true
                    )
                }

                guard let token, !token.isEmpty else {
                    errorMessage = "אימות נכשל. נסה/י שוב."
                    return
                }

                reauthToken = token
                step = .enterNewValue
            } catch {
                errorMessage = ProfileContactChangeService.message(for: error)
            }
        }
    }

    private func sendNewContactCode() {
        guard FirebaseApp.app() != nil, let selectedField else {
            errorMessage = "אין חיבור לשרת."
            return
        }

        isWorking = true
        errorMessage = ""

        let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = selectedField == .email ? trimmed.lowercased() : UserAccountService.normalizedPhone(trimmed)

        Task { @MainActor in
            defer { isWorking = false }
            do {
                switch selectedField {
                case .email:
                    try await EmailAuthService.shared.sendProfileVerificationCode(to: normalized)
                case .phone:
                    try await PhoneAuthService.shared.sendProfileVerificationCode(to: normalized)
                }

                newValue = normalized
                step = .verifyNewValue
            } catch {
                errorMessage = ProfileContactChangeService.message(for: error)
            }
        }
    }

    private func confirmContactChange() {
        guard FirebaseApp.app() != nil, let selectedField else {
            errorMessage = "אין חיבור לשרת."
            return
        }

        isWorking = true
        errorMessage = ""

        Task { @MainActor in
            defer { isWorking = false }
            do {
                let idToken = try await accountService.ensureFreshIDTokenForCloudCall()

                switch selectedField {
                case .email:
                    _ = try await EmailAuthService.shared.verifyProfileCode(
                        newValueCode,
                        for: newValue,
                        idToken: idToken,
                        finalizeProfileContact: true,
                        reauthToken: reauthToken
                    )
                case .phone:
                    _ = try await PhoneAuthService.shared.verifyProfileCode(
                        newValueCode,
                        for: newValue,
                        idToken: idToken,
                        finalizeProfileContact: true,
                        reauthToken: reauthToken
                    )
                }

                accountService.applyProfileContactUpdate(field: selectedField, value: newValue)
                await accountService.refreshCurrentProfileFromServer()

                statusMessage = selectedField == .phone ? "הטלפון עודכן בהצלחה." : "המייל עודכן בהצלחה."
                step = .done
            } catch {
                errorMessage = ProfileContactChangeService.message(for: error)
            }
        }
    }

    private func maskEmail(_ email: String) -> String {
        let parts = email.split(separator: "@", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return email }
        let visible = String(parts[0].prefix(2))
        return "\(visible)***@\(parts[1])"
    }

    private func maskPhone(_ phone: String) -> String {
        guard phone.count > 4 else { return phone }
        return "\(phone.prefix(3))***\(phone.suffix(2))"
    }
}

private enum ProfileContactChangeService {
    static func message(for error: Error) -> String {
        if let emailError = error as? EmailAuthError {
            return emailError.errorDescription ?? "שגיאת אימות מייל."
        }
        if let phoneError = error as? PhoneAuthError {
            return phoneError.errorDescription ?? "שגיאת אימות טלפון."
        }
        if let accountError = error as? UserAccountService.UserAccountError {
            return accountError.errorDescription ?? "יש להתחבר מחדש."
        }

        let nsError = error as NSError
        if nsError.domain == FunctionsErrorDomain,
           let message = nsError.userInfo[FunctionsErrorDetailsKey] as? String,
           !message.isEmpty {
            return message
        }
        if let localized = error as? LocalizedError,
           let description = localized.errorDescription,
           !description.isEmpty {
            return description
        }
        return error.localizedDescription
    }
}
