import Combine
import FirebaseAuth
import FirebaseCore
import UIKit

enum PhoneAuthError: LocalizedError {
    case firebaseUnavailable
    case missingVerificationID
    case invalidVerificationCode
    case invalidPhoneNumber
    case tooManyRequests
    case pushNotificationsNotConfigured
    case simulatorRequiresTestNumber

    var errorDescription: String? {
        switch self {
        case .firebaseUnavailable:
            return "Firebase לא מחובר."
        case .missingVerificationID:
            return "לא נשלח קוד אימות. נסה שוב."
        case .invalidVerificationCode:
            return "קוד האימות שגוי."
        case .invalidPhoneNumber:
            return "מספר הטלפון לא תקין."
        case .tooManyRequests:
            return "יותר מדי ניסיונות. נסה שוב בעוד כמה דקות."
        case .pushNotificationsNotConfigured:
            return "אימות SMS דורש Push Notifications (דורש חשבון Apple Developer בתשלום). בינתיים הרץ בסימulator עם מספר בדיקה מ-Firebase Console."
        case .simulatorRequiresTestNumber:
            return "בסימולטור: הוסף מספר בדיקה ב-Firebase Console → Authentication → Phone → Phone numbers for testing."
        }
    }
}

final class PhoneAuthUIDelegate: NSObject, AuthUIDelegate {
    func present(_ viewControllerToPresent: UIViewController, animated: Bool, completion: (() -> Void)?) {
        guard let presenter = Self.topViewController() else {
            completion?()
            return
        }
        presenter.present(viewControllerToPresent, animated: animated, completion: completion)
    }

    func dismiss(animated: Bool, completion: (() -> Void)?) {
        guard let presenter = Self.topViewController() else {
            completion?()
            return
        }
        presenter.dismiss(animated: animated, completion: completion)
    }

    private static func topViewController(base: UIViewController? = nil) -> UIViewController? {
        let root = base ?? UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)?
            .rootViewController

        if let navigation = root as? UINavigationController {
            return topViewController(base: navigation.visibleViewController)
        }
        if let tab = root as? UITabBarController {
            return topViewController(base: tab.selectedViewController)
        }
        if let presented = root?.presentedViewController {
            return topViewController(base: presented)
        }
        return root
    }
}

@MainActor
final class PhoneAuthService: ObservableObject {

    static let shared = PhoneAuthService()

    @Published private(set) var verificationID: String?
    @Published private(set) var isSendingCode = false
    @Published private(set) var isVerifyingCode = false

    private let uiDelegate = PhoneAuthUIDelegate()

    private init() {}

    func sendVerificationCode(to phone: String) async throws {
        guard FirebaseApp.app() != nil else {
            throw PhoneAuthError.firebaseUnavailable
        }

        isSendingCode = true
        defer { isSendingCode = false }

        let e164Phone = AuthValidation.israeliPhoneToE164(phone)

        let id = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
            PhoneAuthProvider.provider().verifyPhoneNumber(
                e164Phone,
                uiDelegate: uiDelegate
            ) { verificationID, error in
                if let error {
                    continuation.resume(throwing: Self.mapFirebaseError(error))
                    return
                }
                guard let verificationID else {
                    continuation.resume(throwing: PhoneAuthError.missingVerificationID)
                    return
                }
                continuation.resume(returning: verificationID)
            }
        }

        verificationID = id
    }

    func verifyCode(_ code: String) async throws -> AuthDataResult {
        guard FirebaseApp.app() != nil else {
            throw PhoneAuthError.firebaseUnavailable
        }
        guard let verificationID else {
            throw PhoneAuthError.missingVerificationID
        }

        let trimmedCode = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard AuthValidation.isValidVerificationCode(trimmedCode) else {
            throw PhoneAuthError.invalidVerificationCode
        }

        isVerifyingCode = true
        defer { isVerifyingCode = false }

        let credential = PhoneAuthProvider.provider().credential(
            withVerificationID: verificationID,
            verificationCode: trimmedCode
        )

        return try await Auth.auth().signIn(with: credential)
    }

    func resetVerificationState() {
        verificationID = nil
    }

    static func israeliPhoneToE164(_ phone: String) -> String {
        var digits = phone.filter(\.isNumber)

        if digits.hasPrefix("972") {
            return "+\(digits)"
        }

        if digits.hasPrefix("0") {
            digits.removeFirst()
        }

        return "+972\(digits)"
    }

    static func normalizedPhone(_ phone: String) -> String {
        UserAccountService.normalizedPhone(phone)
    }

    private static func mapFirebaseError(_ error: Error) -> Error {
        let message = error.localizedDescription.lowercased()
        let nsError = error as NSError

        if message.contains("swizzling")
            || message.contains("canhandlenotification")
            || nsError.code == 17054 {
            return PhoneAuthError.pushNotificationsNotConfigured
        }

        if message.contains("invalid-phone-number") || nsError.code == 17044 {
            return PhoneAuthError.invalidPhoneNumber
        }

        if message.contains("too-many-requests") || nsError.code == 17010 {
            return PhoneAuthError.tooManyRequests
        }

        #if targetEnvironment(simulator)
        if message.contains("recaptcha") || message.contains("web") {
            return PhoneAuthError.simulatorRequiresTestNumber
        }
        #endif

        return error
    }
}
