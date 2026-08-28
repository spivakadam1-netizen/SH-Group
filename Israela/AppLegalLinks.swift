import SwiftUI

/// קישורים משפטיים ל-App Store / TestFlight.
enum AppLegalLinks {
    private static let hostingBase = "https://israelaapp.com"

    static let privacyPolicyURLString = "https://israelaapp.com/privacy/"
    static let termsOfUseURLString = "https://israelaapp.com/terms/"

    /// חובה ב-App Store Connect וב-External TestFlight.
    static let privacyPolicyURL: URL? = URL(string: privacyPolicyURLString)
    static let termsOfUseURL: URL? = URL(string: termsOfUseURLString)

    /// Support URL — חובה ב-App Store Connect.
    static let supportURL: URL? = URL(string: "\(hostingBase)/support/")

    static let supportEmail = "support@israelaapp.com"
}

/// מדיניות פרטיות + תמיכה — במסך כניסה / התחברות.
struct AppAuthEntryLegalFooter: View {
    var body: some View {
        HStack(spacing: 16) {
            if let privacyURL = AppLegalLinks.privacyPolicyURL {
                Link("מדיניות פרטיות", destination: privacyURL)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppBrand.deepBlue)
            }

            if let supportURL = AppLegalLinks.supportURL {
                Link("תמיכה", destination: supportURL)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(AppBrand.deepBlue)
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .frame(maxWidth: .infinity)
    }
}

/// תיבת סימון — חובה לאשר תנאי שימוש לפני הרשמה.
struct TermsOfUseConsent: View {
    @Binding var isAccepted: Bool

    var body: some View {
        Button {
            isAccepted.toggle()
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: isAccepted ? "checkmark.square.fill" : "square")
                    .font(.system(size: 22))
                    .foregroundStyle(isAccepted ? AppBrand.deepBlue : Color.secondary)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        Text("אני מאשר/ת את")
                            .foregroundStyle(AppBrand.navy)

                        if let termsURL = AppLegalLinks.termsOfUseURL {
                            Link("תנאי השימוש", destination: termsURL)
                                .fontWeight(.semibold)
                                .foregroundStyle(AppBrand.deepBlue)
                        } else {
                            Text("תנאי השימוש")
                                .fontWeight(.semibold)
                                .foregroundStyle(AppBrand.deepBlue)
                        }
                    }
                    .font(.caption)
                    .multilineTextAlignment(.leading)
                }

                Spacer(minLength: 0)
            }
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, alignment: AppPhysicalAlignment.hebrew)
    }
}
