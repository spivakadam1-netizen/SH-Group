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
    case notificationsDenied
    case recaptchaOrPushRequired
    case apnsTokenNotReady
    case verificationTimedOut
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
            return "לא הצלחנו לשלוח SMS. נסה שוב — אם מופיע מסך אימות, השלם אותו."
        case .notificationsDenied:
            return "התראות כבויות. הגדרות → ישראלה → התראות → אפשר התראות, ואז נסה שוב."
        case .recaptchaOrPushRequired:
            return "ממתין לאימות Firebase. אם מופיע מסך «אני לא רובוט» — סמן/י אותו והמתן/י. אחרת סגור/י ופתח/י את האפליקציה ונסה/י שוב."
        case .apnsTokenNotReady:
            return "ממתין לחיבור Push מה-iPhone. סגור ופתח את האפליקציה, אשר התראות, ונסה שוב."
        case .verificationTimedOut:
            return "שליחת הקוד נמשכה יותר מדי. בדוק חיבור לאינטרנט ונסה שוב."
        case .simulatorRequiresTestNumber:
            return "בסימולטור: הוסף מספר בדיקה ב-Firebase Console → Authentication → Phone → Phone numbers for testing."
        }
    }
}

final class PhoneAuthUIDelegate: NSObject, AuthUIDelegate {
    func present(_ viewControllerToPresent: UIViewController, animated: Bool, completion: (() -> Void)?) {
        DispatchQueue.main.async {
            self.presentWithRetry(viewControllerToPresent, animated: animated, completion: completion, attempt: 0)
        }
    }

    private func presentWithRetry(
        _ viewController: UIViewController,
        animated: Bool,
        completion: (() -> Void)?,
        attempt: Int
    ) {
        guard let presenter = Self.bestPresenter() else {
            guard attempt < 8 else {
                #if DEBUG
                print("PhoneAuthUIDelegate: no presenter after retries — reCAPTCHA cannot show")
                #endif
                completion?()
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                self.presentWithRetry(viewController, animated: animated, completion: completion, attempt: attempt + 1)
            }
            return
        }

        let host = presenter.presentedViewController ?? presenter
        if host.presentedViewController != nil, attempt < 3 {
            host.dismiss(animated: false) {
                self.presentWithRetry(viewController, animated: animated, completion: completion, attempt: attempt + 1)
            }
            return
        }

        host.present(viewController, animated: animated, completion: completion)
    }

    func dismiss(animated: Bool, completion: (() -> Void)?) {
        DispatchQueue.main.async {
            guard let presenter = Self.bestPresenter() else {
                completion?()
                return
            }
            let host = presenter.presentedViewController ?? presenter
            if host.presentedViewController != nil {
                host.dismiss(animated: animated, completion: completion)
            } else {
                completion?()
            }
        }
    }

    private static func bestPresenter() -> UIViewController? {
        if let anchor = AuthPresentationAnchor.shared.viewController {
            return anchor
        }
        return topViewController()
    }

    private static func topViewController(base: UIViewController? = nil) -> UIViewController? {
        if let base {
            return topMost(from: base)
        }

        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        for scene in scenes {
            for window in scene.windows.reversed() where !window.isHidden {
                if let root = window.rootViewController {
                    return topMost(from: root)
                }
            }
        }
        return nil
    }

    private static func topMost(from controller: UIViewController) -> UIViewController {
        if let presented = controller.presentedViewController {
            return topMost(from: presented)
        }
        if let navigation = controller as? UINavigationController,
           let visible = navigation.visibleViewController {
            return topMost(from: visible)
        }
        if let tab = controller as? UITabBarController,
           let selected = tab.selectedViewController {
            return topMost(from: selected)
        }
        return controller
    }
}

@MainActor
final class PhoneAuthService: ObservableObject {

    static let shared = PhoneAuthService()

    @Published private(set) var verificationID: String?
    @Published private(set) var isSendingCode = false
    @Published private(set) var isVerifyingCode = false
    @Published private(set) var sendStatusMessage = ""

    private let uiDelegate = PhoneAuthUIDelegate()

    private init() {}

    func sendVerificationCode(to phone: String) async throws {
        guard FirebaseApp.app() != nil else {
            throw PhoneAuthError.firebaseUnavailable
        }

        isSendingCode = true
        sendStatusMessage = "שולח קוד SMS..."
        defer {
            isSendingCode = false
            sendStatusMessage = ""
        }

        await AppPushNotificationManager.shared.prepareForPhoneAuthBestEffort()

        let e164Phone = AuthValidation.israeliPhoneToE164(phone)
        let id = try await withTimeout(seconds: 90) {
            try await self.requestVerificationIDWithRetry(for: e164Phone)
        }

        verificationID = id
    }

    private func requestVerificationIDWithRetry(for e164Phone: String) async throws -> String {
        do {
            return try await requestVerificationID(for: e164Phone)
        } catch let error as PhoneAuthError {
            if case .recaptchaOrPushRequired = error {
                await AppPushNotificationManager.shared.prepareForPhoneAuthBestEffort()
                try await Task.sleep(nanoseconds: 800_000_000)
                return try await requestVerificationID(for: e164Phone)
            }
            throw error
        } catch {
            let nsError = error as NSError
            if nsError.code == 17054 {
                await AppPushNotificationManager.shared.prepareForPhoneAuthBestEffort()
                try await Task.sleep(nanoseconds: 800_000_000)
                return try await requestVerificationID(for: e164Phone)
            }
            throw error
        }
    }

    private func requestVerificationID(for e164Phone: String) async throws -> String {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
            PhoneAuthProvider.provider().verifyPhoneNumber(
                e164Phone,
                uiDelegate: uiDelegate
            ) { verificationID, error in
                Task { @MainActor in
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
        }
    }

    private func withTimeout<T>(
        seconds: TimeInterval,
        operation: @escaping () async throws -> T
    ) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask {
                try await operation()
            }
            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                throw PhoneAuthError.verificationTimedOut
            }

            guard let result = try await group.next() else {
                throw PhoneAuthError.verificationTimedOut
            }
            group.cancelAll()
            return result
        }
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

        let result = try await Auth.auth().signIn(with: credential)
        UserAccountService.shared.markFirebaseSignedIn()
        return result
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

        #if DEBUG
        print("PhoneAuth Firebase error [\(nsError.code)]: \(error.localizedDescription)")
        #endif

        if message.contains("invalid-phone-number") || nsError.code == 17044 {
            return PhoneAuthError.invalidPhoneNumber
        }

        if message.contains("too-many-requests") || nsError.code == 17010 {
            return PhoneAuthError.tooManyRequests
        }

        if message.contains("swizzling")
            || message.contains("canhandlenotification")
            || message.contains("apns")
            || nsError.code == 17054 {
            return PhoneAuthError.recaptchaOrPushRequired
        }

        #if targetEnvironment(simulator)
        if message.contains("recaptcha") || message.contains("web") {
            return PhoneAuthError.simulatorRequiresTestNumber
        }
        #endif

        #if DEBUG
        return error
        #endif

        return error
    }
}
