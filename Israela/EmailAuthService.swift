import Combine
import FirebaseAuth
import FirebaseCore
import FirebaseFunctions
import Foundation

enum EmailVerificationDelivery: String {
    case sixDigitCode
    case signInLink
}

enum EmailAuthError: LocalizedError {
    case firebaseUnavailable
    case invalidEmail
    case invalidVerificationCode
    case wrongVerificationCode
    case codeExpiredOrUsed
    case tooManyAttempts
    case deliveryNotConfigured
    case signInFailed
    case signInAfterVerifyFailed
    case functionsUnavailable
    case emailLinkNotEnabled

    var errorDescription: String? {
        switch self {
        case .firebaseUnavailable:
            return "אין חיבור לשרת."
        case .invalidEmail:
            return "כתובת אימייל לא תקינה."
        case .invalidVerificationCode:
            return "הקוד חייב להיות 6 ספרות בדיוק."
        case .wrongVerificationCode:
            return "קוד האימות שגוי. ודא/י שזה הקוד האחרון מהמייל (לא מייל ישן)."
        case .codeExpiredOrUsed:
            return "הקוד פג או כבר נוצל. לחץ/י «שלח קוד חדש» ונסה/י שוב."
        case .tooManyAttempts:
            return "יותר מדי ניסיונות. לחץ/י «שלח קוד חדש»."
        case .deliveryNotConfigured:
            return "שליחת מייל לא הוגדרה בשרת."
        case .signInFailed:
            return "לא הצלחנו להשלים את האימות. שלח/י קוד מחדש ונסה/י שוב."
        case .signInAfterVerifyFailed:
            return "הקוד נכון, אבל הכניסה נכשלה. שלח/י קוד מחדש ונסה/י שוב."
        case .functionsUnavailable:
            return "שרת האימות לא זמין. נסה/י שוב בעוד דקה."
        case .emailLinkNotEnabled:
            return "שליחת אימות במייל לא זמינה כרגע. נסה/י שוב בעוד דקה."
        }
    }
}

@MainActor
final class EmailAuthService: ObservableObject {

    static let shared = EmailAuthService()

    @Published private(set) var isSendingCode = false
    @Published private(set) var isVerifyingCode = false
    @Published private(set) var isSigningIn = false
    @Published private(set) var sendStatusMessage = ""
    @Published private(set) var pendingEmail: String?
    @Published private(set) var deliveryMode: EmailVerificationDelivery = .sixDigitCode

    private static let pendingEmailKey = "pendingEmailSignIn"
    private static let deliveryModeKey = "pendingEmailDeliveryMode"
    private static let continueURL = "https://israela-2e902.firebaseapp.com/finishSignIn"

    private var functions: Functions {
        Functions.functions(region: "us-central1")
    }

    private init() {
        pendingEmail = UserDefaults.standard.string(forKey: Self.pendingEmailKey)
        if let raw = UserDefaults.standard.string(forKey: Self.deliveryModeKey),
           let mode = EmailVerificationDelivery(rawValue: raw) {
            deliveryMode = mode
        }
    }

    /// שולח אימות מייל — קודם 6 ספרות מהשרת; אם SMTP חסר, Firebase שולח קישור אוטומטית.
    func sendVerificationCode(to email: String) async throws {
        guard FirebaseApp.app() != nil else {
            throw EmailAuthError.firebaseUnavailable
        }

        let normalizedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard AuthValidation.isValidEmail(normalizedEmail) else {
            throw EmailAuthError.invalidEmail
        }

        isSendingCode = true
        sendStatusMessage = "שולח אימות למייל..."
        defer {
            isSendingCode = false
            sendStatusMessage = ""
        }

        do {
            try await sendSixDigitCodeViaCloudFunction(normalizedEmail)
            deliveryMode = .sixDigitCode
            persistPendingEmail(normalizedEmail, mode: .sixDigitCode)
        } catch {
            let mapped = (error as? EmailAuthError) ?? mapFunctionsError(error)
            if let mapped {
                switch mapped {
                case .deliveryNotConfigured, .functionsUnavailable:
                    try await sendSignInLinkViaFirebase(normalizedEmail)
                    deliveryMode = .signInLink
                    persistPendingEmail(normalizedEmail, mode: .signInLink)
                default:
                    throw mapped
                }
            } else {
                throw error
            }
        }
    }

    func verifyCode(_ code: String, for email: String) async throws {
        guard deliveryMode == .sixDigitCode else {
            throw EmailAuthError.invalidVerificationCode
        }

        guard FirebaseApp.app() != nil else {
            throw EmailAuthError.firebaseUnavailable
        }

        let normalizedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let trimmedCode = AuthValidation.normalizedSixDigitCode(code)
        guard AuthValidation.isValidSixDigitVerificationCode(trimmedCode) else {
            throw EmailAuthError.invalidVerificationCode
        }

        isVerifyingCode = true
        defer { isVerifyingCode = false }

        do {
            let result = try await functions
                .httpsCallable("verifyEmailAuthCode")
                .call([
                    "email": normalizedEmail,
                    "code": trimmedCode
                ])

            guard let data = result.data as? [String: Any] else {
                throw EmailAuthError.signInFailed
            }

            do {
                if let oneTimePassword = data["oneTimePassword"] as? String, !oneTimePassword.isEmpty {
                    try await signInWithEmailPassword(email: normalizedEmail, password: oneTimePassword)
                } else if let customToken = data["customToken"] as? String, !customToken.isEmpty {
                    try await signIn(withCustomToken: customToken)
                } else {
                    throw EmailAuthError.signInFailed
                }
            } catch let authError as EmailAuthError {
                throw authError
            } catch {
                if Auth.auth().currentUser == nil {
                    throw EmailAuthError.signInAfterVerifyFailed
                }
            }

            clearPendingEmail()
            UserAccountService.shared.markFirebaseSignedIn()
        } catch let authError as EmailAuthError {
            throw authError
        } catch {
            if let mapped = mapFunctionsError(error) {
                throw mapped
            }
            throw error
        }
    }

    @discardableResult
    func handleIncomingLink(_ url: URL) -> Bool {
        guard FirebaseApp.app() != nil else { return false }

        let link = url.absoluteString
        guard Auth.auth().isSignIn(withEmailLink: link) else {
            return false
        }

        Task { @MainActor in
            do {
                try await completeSignIn(with: link)
            } catch {
                #if DEBUG
                print("Email link sign-in failed: \(error.localizedDescription)")
                #endif
            }
        }
        return true
    }

    func completeSignIn(with link: String) async throws {
        guard FirebaseApp.app() != nil else {
            throw EmailAuthError.firebaseUnavailable
        }

        guard let email = pendingEmail ?? UserDefaults.standard.string(forKey: Self.pendingEmailKey) else {
            throw EmailAuthError.signInFailed
        }

        guard Auth.auth().isSignIn(withEmailLink: link) else {
            throw EmailAuthError.signInFailed
        }

        isSigningIn = true
        defer { isSigningIn = false }

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            Auth.auth().signIn(withEmail: email, link: link) { _, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }

        UserAccountService.shared.markFirebaseSignedIn()
        clearPendingEmail()
    }

    func resetVerificationState() {
        clearPendingEmail()
    }

    /// שליחת קוד 6 ספרות לשינוי פרטים בפרופיל (ללא fallback לקישור).
    func sendProfileVerificationCode(to email: String) async throws {
        guard FirebaseApp.app() != nil else {
            throw EmailAuthError.firebaseUnavailable
        }

        let normalizedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard AuthValidation.isValidEmail(normalizedEmail) else {
            throw EmailAuthError.invalidEmail
        }

        try await sendSixDigitCodeViaCloudFunction(normalizedEmail)
    }

    /// אימות קוד לשינוי פרטים — לא מחליף את סשן ההתחברות.
    func verifyProfileCode(
        _ code: String,
        for email: String,
        idToken: String,
        issueReauthToken: Bool = false,
        finalizeProfileContact: Bool = false,
        reauthToken: String? = nil
    ) async throws -> String? {
        guard FirebaseApp.app() != nil else {
            throw EmailAuthError.firebaseUnavailable
        }

        let normalizedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let trimmedCode = AuthValidation.normalizedSixDigitCode(code)
        guard AuthValidation.isValidSixDigitVerificationCode(trimmedCode) else {
            throw EmailAuthError.invalidVerificationCode
        }

        var payload: [String: Any] = [
            "email": normalizedEmail,
            "code": trimmedCode,
            "idToken": idToken,
            "verifyOnly": true
        ]
        if finalizeProfileContact {
            payload["finalizeProfileContact"] = true
            payload["field"] = ProfileContactField.email.rawValue
            payload["reauthToken"] = reauthToken ?? ""
        } else if issueReauthToken {
            payload["issueReauthToken"] = true
        }

        let result = try await functions
            .httpsCallable("verifyEmailAuthCode")
            .call(payload)

        if finalizeProfileContact {
            return nil
        }

        guard let data = result.data as? [String: Any] else { return nil }
        return data["reauthToken"] as? String
    }

    private func sendSixDigitCodeViaCloudFunction(_ email: String) async throws {
        sendStatusMessage = "שולח קוד בן 6 ספרות..."
        let result = try await functions
            .httpsCallable("sendEmailAuthCode")
            .call(["email": email])

        if let data = result.data as? [String: Any],
           data["configured"] as? Bool == false {
            throw EmailAuthError.deliveryNotConfigured
        }
    }

    private func sendSignInLinkViaFirebase(_ email: String) async throws {
        sendStatusMessage = "שולח קישור אימות למייל..."

        let settings = ActionCodeSettings()
        settings.url = URL(string: Self.continueURL)!
        settings.handleCodeInApp = true
        settings.setIOSBundleID(Bundle.main.bundleIdentifier!)

        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            Auth.auth().sendSignInLink(toEmail: email, actionCodeSettings: settings) { error in
                if let error {
                    continuation.resume(throwing: Self.mapFirebaseAuthError(error))
                } else {
                    continuation.resume()
                }
            }
        }
    }

    private func signIn(withCustomToken token: String) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            Auth.auth().signIn(withCustomToken: token) { _, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    private func signInWithEmailPassword(email: String, password: String) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            Auth.auth().signIn(withEmail: email, password: password) { _, error in
                if let error {
                    continuation.resume(throwing: Self.mapFirebaseAuthError(error))
                } else {
                    continuation.resume()
                }
            }
        }
    }

    private func persistPendingEmail(_ email: String, mode: EmailVerificationDelivery) {
        pendingEmail = email
        deliveryMode = mode
        UserDefaults.standard.set(email, forKey: Self.pendingEmailKey)
        UserDefaults.standard.set(mode.rawValue, forKey: Self.deliveryModeKey)
    }

    private func clearPendingEmail() {
        pendingEmail = nil
        deliveryMode = .sixDigitCode
        UserDefaults.standard.removeObject(forKey: Self.pendingEmailKey)
        UserDefaults.standard.removeObject(forKey: Self.deliveryModeKey)
    }

    private func mapFunctionsError(_ error: Error) -> EmailAuthError? {
        let nsError = error as NSError
        let message = functionsErrorMessage(error).lowercased()

        if nsError.domain == FunctionsErrorDomain {
            switch FunctionsErrorCode(rawValue: nsError.code) {
            case .notFound:
                if message.contains("קוד") || message.contains("code") {
                    return .codeExpiredOrUsed
                }
                return .functionsUnavailable
            case .unavailable:
                return .functionsUnavailable
            case .deadlineExceeded:
                return .codeExpiredOrUsed
            case .failedPrecondition:
                return .deliveryNotConfigured
            case .invalidArgument:
                return .invalidEmail
            case .permissionDenied:
                if message.contains("יותר מדי") || message.contains("too many") {
                    return .tooManyAttempts
                }
                if message.contains("שגוי") || message.contains("wrong") {
                    return .wrongVerificationCode
                }
                return .signInFailed
            case .internal:
                if message.contains("כניסה נכשלה") || message.contains("signblob") || message.contains("insufficient-permission") {
                    return .signInAfterVerifyFailed
                }
                return .signInFailed
            default:
                break
            }
        }

        if message.contains("not-found") || message.contains("לא נמצא קוד") {
            return .codeExpiredOrUsed
        }
        if message.contains("deadline-exceeded") || message.contains("פג תוקף") {
            return .codeExpiredOrUsed
        }
        if message.contains("unavailable") {
            return .functionsUnavailable
        }
        if message.contains("failed-precondition") || message.contains("smtp") || message.contains("לא הוגדר") || message.contains("token creator") {
            return .deliveryNotConfigured
        }
        if message.contains("internal") || message.contains("כניסה נכשלה") {
            return .signInAfterVerifyFailed
        }

        return nil
    }

    private func functionsErrorMessage(_ error: Error) -> String {
        let nsError = error as NSError
        if let details = nsError.userInfo[FunctionsErrorDetailsKey] as? String, !details.isEmpty {
            return details
        }
        return error.localizedDescription
    }

    private static func mapFirebaseAuthError(_ error: Error) -> Error {
        let message = error.localizedDescription.lowercased()
        if message.contains("operation-not-allowed") || message.contains("not enabled") {
            return EmailAuthError.emailLinkNotEnabled
        }
        return error
    }
}
