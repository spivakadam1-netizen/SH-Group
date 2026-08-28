import Foundation

enum AuthValidation {

    /// הרשמה והתחברות — אימות OTP ב-WhatsApp בלבד; מייל נשמר לפרופיל ולאימות זהות.
    static let usesWhatsAppOnlyVerification = true

    static func isValidEmail(_ email: String) -> Bool {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 5, trimmed.count <= 254 else { return false }

        let pattern = #"^[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}$"#
        return trimmed.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    static func isValidIsraeliMobile(_ phone: String) -> Bool {
        let digits = phone.filter(\.isNumber)
        return digits.count == 10 && digits.hasPrefix("05")
    }

    static func isValidVerificationCode(_ code: String) -> Bool {
        let digits = code.filter(\.isNumber)
        return digits.count >= 4 && digits.count <= 8
    }

    /// קוד אימות במייל — בדיוק 6 ספרות אקראיות.
    static func isValidSixDigitVerificationCode(_ code: String) -> Bool {
        let digits = code.filter(\.isNumber)
        return digits.count == 6
    }

    static func normalizedSixDigitCode(_ code: String) -> String {
        String(code.filter(\.isNumber).prefix(6))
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

    static func normalizedPhoneFromE164(_ e164: String) -> String {
        UserAccountService.normalizedPhone(e164)
    }
}
