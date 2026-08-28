import Combine
import FirebaseAuth
import FirebaseCore
import FirebaseFunctions
import Foundation

enum PhoneAuthError: LocalizedError {
    case firebaseUnavailable
    case invalidVerificationCode
    case invalidPhoneNumber
    case wrongVerificationCode
    case codeExpiredOrUsed
    case tooManyAttempts
    case deliveryNotConfigured
    case signInFailed
    case signInAfterVerifyFailed
    case functionsUnavailable
    case missingPendingPhone
    case verificationTimedOut

    var errorDescription: String? {
        switch self {
        case .firebaseUnavailable:
            return "אין חיבור לשרת."
        case .invalidVerificationCode:
            return "קוד האימות חייב להיות 6 ספרות."
        case .invalidPhoneNumber:
            return "מספר הטלפון לא תקין."
        case .wrongVerificationCode:
            return "קוד האימות שגוי. ודא/י שזה הקוד האחרון מ-WhatsApp."
        case .codeExpiredOrUsed:
            return "הקוד פג או כבר נוצל. לחץ/י «שלח קוד מחדש» ונסה/י שוב."
        case .tooManyAttempts:
            return "יותר מדי ניסיונות. לחץ/י «שלח קוד מחדש»."
        case .deliveryNotConfigured:
            return "שליחת קוד WhatsApp לא הוגדרה בשרת."
        case .signInFailed:
            return "לא הצלחנו להשלים את האימות. שלח/י קוד מחדש ונסה/י שוב."
        case .signInAfterVerifyFailed:
            return "הקוד נכון, אבל הכניסה נכשלה. נסה/י «שלח קוד מחדש»."
        case .functionsUnavailable:
            return "שרת האימות לא זמין. נסה/י שוב בעוד דקה."
        case .missingPendingPhone:
            return "לא נשלח קוד אימות. נסה/י שוב."
        case .verificationTimedOut:
            return "שליחת הקוד נמשכה יותר מדי. בדוק/י חיבור לאינטרנט ונסה/י שוב."
        }
    }
}

@MainActor
final class PhoneAuthService: ObservableObject {

    static let shared = PhoneAuthService()

    enum VerificationChannel: String {
        case sms
        case whatsapp
    }

    @Published private(set) var isSendingCode = false
    @Published private(set) var isVerifyingCode = false
    @Published private(set) var sendStatusMessage = ""
    @Published private(set) var pendingPhone: String?

    private static let pendingPhoneKey = "pendingPhoneSignIn"

    private var functions: Functions {
        Functions.functions(region: "us-central1")
    }

    private init() {
        pendingPhone = UserDefaults.standard.string(forKey: Self.pendingPhoneKey)
    }

    func sendVerificationCode(to phone: String, channel: VerificationChannel = .sms) async throws {
        guard FirebaseApp.app() != nil else {
            throw PhoneAuthError.firebaseUnavailable
        }

        let normalizedPhone = Self.normalizedPhone(phone)
        guard AuthValidation.isValidIsraeliMobile(normalizedPhone) else {
            throw PhoneAuthError.invalidPhoneNumber
        }

        isSendingCode = true
        sendStatusMessage = channel == .whatsapp ? "שולח קוד WhatsApp..." : "שולח קוד SMS..."
        defer {
            isSendingCode = false
            sendStatusMessage = ""
        }

        let result = try await functions
            .httpsCallable("sendPhoneAuthCode")
            .call([
                "phone": normalizedPhone,
                "channel": channel.rawValue
            ])

        if let data = result.data as? [String: Any],
           data["configured"] as? Bool == false {
            throw PhoneAuthError.deliveryNotConfigured
        }

        persistPendingPhone(normalizedPhone)
    }

    func verifyAndLinkPhone(_ code: String) async throws {
        guard FirebaseApp.app() != nil else {
            throw PhoneAuthError.firebaseUnavailable
        }
        guard let pendingPhone else {
            throw PhoneAuthError.missingPendingPhone
        }

        let trimmedCode = AuthValidation.normalizedSixDigitCode(code)
        guard AuthValidation.isValidSixDigitVerificationCode(trimmedCode) else {
            throw PhoneAuthError.invalidVerificationCode
        }

        let idToken = try await UserAccountService.shared.ensureFreshIDTokenForCloudCall()

        isVerifyingCode = true
        defer { isVerifyingCode = false }

        do {
            _ = try await functions
                .httpsCallable("verifyPhoneAuthCode")
                .call([
                    "phone": pendingPhone,
                    "code": trimmedCode,
                    "linkToExistingUser": true,
                    "idToken": idToken
                ])

            clearPendingPhone()
        } catch let authError as PhoneAuthError {
            throw authError
        } catch {
            if let mapped = mapFunctionsError(error) {
                throw mapped
            }
            throw error
        }
    }

    func verifyCode(_ code: String) async throws -> AuthDataResult {
        guard FirebaseApp.app() != nil else {
            throw PhoneAuthError.firebaseUnavailable
        }
        guard let pendingPhone else {
            throw PhoneAuthError.missingPendingPhone
        }

        let trimmedCode = AuthValidation.normalizedSixDigitCode(code)
        guard AuthValidation.isValidSixDigitVerificationCode(trimmedCode) else {
            throw PhoneAuthError.invalidVerificationCode
        }

        isVerifyingCode = true
        defer { isVerifyingCode = false }

        do {
            let result = try await functions
                .httpsCallable("verifyPhoneAuthCode")
                .call([
                    "phone": pendingPhone,
                    "code": trimmedCode
                ])

            guard let data = result.data as? [String: Any],
                  let customToken = data["customToken"] as? String,
                  !customToken.isEmpty else {
                throw PhoneAuthError.signInFailed
            }

            let authResult = try await signIn(withCustomToken: customToken)
            clearPendingPhone()
            UserAccountService.shared.markFirebaseSignedIn()
            return authResult
        } catch let authError as PhoneAuthError {
            throw authError
        } catch {
            if let mapped = mapFunctionsError(error) {
                throw mapped
            }
            throw error
        }
    }

    func resetVerificationState() {
        clearPendingPhone()
    }

    /// שליחת קוד SMS לשינוי פרטים בפרופיל.
    func sendProfileVerificationCode(to phone: String) async throws {
        try await sendVerificationCode(to: phone)
    }

    /// אימות קוד לשינוי פרטים — לא מחליף את סשן ההתחברות.
    func verifyProfileCode(
        _ code: String,
        for phone: String,
        idToken: String,
        issueReauthToken: Bool = false,
        finalizeProfileContact: Bool = false,
        reauthToken: String? = nil
    ) async throws -> String? {
        guard FirebaseApp.app() != nil else {
            throw PhoneAuthError.firebaseUnavailable
        }

        let normalizedPhone = Self.normalizedPhone(phone)
        let trimmedCode = AuthValidation.normalizedSixDigitCode(code)
        guard AuthValidation.isValidSixDigitVerificationCode(trimmedCode) else {
            throw PhoneAuthError.invalidVerificationCode
        }

        var payload: [String: Any] = [
            "phone": normalizedPhone,
            "code": trimmedCode,
            "idToken": idToken,
            "verifyOnly": true
        ]
        if finalizeProfileContact {
            payload["finalizeProfileContact"] = true
            payload["field"] = ProfileContactField.phone.rawValue
            payload["reauthToken"] = reauthToken ?? ""
        } else if issueReauthToken {
            payload["issueReauthToken"] = true
        }

        let result = try await functions
            .httpsCallable("verifyPhoneAuthCode")
            .call(payload)

        if finalizeProfileContact {
            return nil
        }

        guard let data = result.data as? [String: Any] else { return nil }
        return data["reauthToken"] as? String
    }

    static func israeliPhoneToE164(_ phone: String) -> String {
        AuthValidation.israeliPhoneToE164(phone)
    }

    static func normalizedPhone(_ phone: String) -> String {
        UserAccountService.normalizedPhone(phone)
    }

    private func signIn(withCustomToken token: String) async throws -> AuthDataResult {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<AuthDataResult, Error>) in
            Auth.auth().signIn(withCustomToken: token) { result, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                guard let result else {
                    continuation.resume(throwing: PhoneAuthError.signInAfterVerifyFailed)
                    return
                }
                continuation.resume(returning: result)
            }
        }
    }

    private func persistPendingPhone(_ phone: String) {
        pendingPhone = phone
        UserDefaults.standard.set(phone, forKey: Self.pendingPhoneKey)
    }

    private func clearPendingPhone() {
        pendingPhone = nil
        UserDefaults.standard.removeObject(forKey: Self.pendingPhoneKey)
    }

    private func mapFunctionsError(_ error: Error) -> PhoneAuthError? {
        let nsError = error as NSError
        let message = functionsErrorMessage(error).lowercased()

        if nsError.domain == FunctionsErrorDomain {
            switch FunctionsErrorCode(rawValue: nsError.code) {
            case .notFound:
                return .codeExpiredOrUsed
            case .unavailable:
                return .functionsUnavailable
            case .deadlineExceeded:
                return .codeExpiredOrUsed
            case .failedPrecondition:
                return .deliveryNotConfigured
            case .invalidArgument:
                return .invalidPhoneNumber
            case .permissionDenied:
                if message.contains("יותר מדי") || message.contains("too many") {
                    return .tooManyAttempts
                }
                if message.contains("שגוי") || message.contains("wrong") {
                    return .wrongVerificationCode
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
        if message.contains("failed-precondition") || message.contains("inforu") {
            return .deliveryNotConfigured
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
}
